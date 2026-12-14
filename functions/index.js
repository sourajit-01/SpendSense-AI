"use strict";
const {init, normalizePayload, providerText} = require("./input");
const {onCall,HttpsError} = require("firebase-functions/v2/https");
const {defineSecret,defineString} = require("firebase-functions/params");
const {initializeApp} = require("firebase-admin/app");
const {getFirestore,Timestamp,FieldValue} = require("firebase-admin/firestore");
const {getAuth} = require("firebase-admin/auth");
const {getStorage} = require("firebase-admin/storage");
initializeApp();
const db=getFirestore();
const key=defineSecret("GEMINI_API_KEY");
const model=defineString("SPENDSENSE_GEMINI_MODEL",{default:"gemini-3.5-flash-lite"});
const region="us-central1";
const endpointOptions={region,timeoutSeconds:45,maxInstances:4};
const reject=(code,message)=>new HttpsError(code,message);
function identity(request,verified=true){
  const {uid,token}=request.auth||{};
  if(!uid)throw reject("unauthenticated","Sign in to continue.");
  if(verified && token.email_verified!==true)throw reject("failed-precondition","Verify your email first, then refresh your sign-in.");
  return {uid,token};
}
async function quota(uid,at=new Date()){
  const day=at.toISOString().slice(0,10);
  const expiry=Timestamp.fromMillis(at.getTime()+4*864e5);
  const local=db.collection("aiQuotas").doc(uid).collection("days").doc(day);
  const global=db.collection("aiGlobal").doc(day);
  const lock=db.collection("accountDeletions").doc(uid);
  await db.runTransaction(async tx=>{
    const [a,b,c]=await tx.getAll(local,global,lock);
    if(c.exists)throw reject("permission-denied","This account is being deleted.");
    if((a.get("count")||0)>=12||(b.get("count")||0)>=150)throw reject("resource-exhausted","AI usage reached today’s limit. Try again tomorrow.");
    tx.set(local,{count:FieldValue.increment(1),expiresAt:expiry},{merge:true});
    tx.set(global,{count:FieldValue.increment(1),expiresAt:expiry},{merge:true});
  });
}
exports.expenseInsights=onCall({...endpointOptions,secrets:[key]},async request=>{
  const {uid}=identity(request);
  let input;
  try{input=normalizePayload(request.data);}catch(error){throw reject("invalid-argument",error.message);}
  const secret=key.value();
  const modelId=model.value();
  if(!secret || !/^[a-zA-Z0-9.-]{3,80}$/.test(modelId))throw reject("failed-precondition","The administrator must configure Gemini.");
  await quota(uid);
  try{
    const response=await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${modelId}:generateContent`,{
      method:"POST",
      headers:{"Content-Type":"application/json","x-goog-api-key":secret},
      signal:AbortSignal.timeout(24000),
      body:JSON.stringify({
        systemInstruction:{parts:[{text:init}]},
        contents:[{role:"user",parts:[{text:JSON.stringify(input)}]}],
        generationConfig:{maxOutputTokens:900,temperature:0.2,thinkingConfig:{thinkingLevel:"low"}},
      }),
    });
    if(response.status===429)throw reject("resource-exhausted","Gemini is temporarily at its usage limit.");
    if([401,403,404].includes(response.status))throw reject("failed-precondition","The administrator must check the Gemini key and model.");
    if(!response.ok)throw reject("unavailable","AI could not answer right now. Try again later.");
    const text=providerText(await response.json());
    if(!text)throw reject("unavailable","No answer was returned. Try a different question.");
    return {text};
  }catch(error){
    if(error instanceof HttpsError)throw error;
    throw reject("unavailable","AI could not answer right now. Try again later.");
  }
});
exports.deleteSpendAccount=onCall({...endpointOptions,timeoutSeconds:120},async request=>{
  const {uid,token}=identity(request,false);
  if(typeof token.auth_time!=="number"||Date.now()/1000-token.auth_time>300)
    throw reject("failed-precondition","Sign out and sign back in before deleting your account.");
  await db.collection("accountDeletions").doc(uid).set({startedAt:FieldValue.serverTimestamp(),expiresAt:Timestamp.fromMillis(Date.now()+4*864e5)});
  await db.recursiveDelete(db.collection("users").doc(uid));
  const storageBucket=process.env.SPENDSENSE_PRIVATE_STORAGE_BUCKET || readDefaultBucket();
  if(storageBucket) await getStorage().bucket(storageBucket).deleteFiles({prefix:`users/${uid}/`});
  await db.recursiveDelete(db.collection("aiQuotas").doc(uid));
  const groups=await db.collection("expenseGroups").where("memberIds","array-contains",uid).get();
  for(const group of groups.docs) {
    await db.runTransaction(async tx=>{
      const stable=await tx.get(group.ref);
      if(!stable.exists)return;
      const current=stable.data();
      const labels={...current.labels,[uid]:"Former member"};
      const memberIds=current.memberIds.filter(member=>member!==uid);
      if(memberIds.length) {
        const owner=current.owner===uid?memberIds[0]:current.owner;
        tx.update(group.ref,{memberIds,labels,owner});
      } else {
        tx.update(group.ref,{memberIds,labels,owner:null});
      }
    });
  }
  await db.collection("groupCounts").doc(uid).delete();
  try{await getAuth().deleteUser(uid);}catch(e){if(e.code!=="auth/user-not-found")throw e;}
  return {deleted:true};
});
function readDefaultBucket(){
  try{return JSON.parse(process.env.FIREBASE_CONFIG||"{}").storageBucket;}catch{return undefined;}
}
Object.assign(exports, require("./groups").endpoints({db,onCall,options:endpointOptions,identity,reject}));
