"use strict";
const {randomBytes}=require("node:crypto");
const {split}=require("./group_math");
const {FieldValue}=require("firebase-admin/firestore");
const currencies=new Set(["INR","USD","EUR","GBP","JPY","AUD","CAD","AED","SGD"]);
const codePattern=/^[0-9A-F]{14}$/;
const idPattern=/^[A-Za-z0-9-]{12,80}$/;
function endpoints({db,onCall,options,identity,reject}){
  const groups=db.collection("expenseGroups");
  async function checked(tx,uid,raw){
    const id=typeof raw==="string"?raw.trim().toUpperCase():"";
    if(!codePattern.test(id))throw reject("invalid-argument","Check the invite code.");
    const ref=groups.doc(id);
    const [record,lock]=await tx.getAll(ref,db.collection("accountDeletions").doc(uid));
    if(lock.exists)throw reject("permission-denied","This account is being deleted.");
    if(!record.exists)throw reject("not-found","No group matches this invite code.");
    return {ref,group:record.data()};
  }
  function nickname(request){
    const name=request.data?.nickname;
    return typeof name==="string"&&name.trim().length>0?name.trim().slice(0,45):"Member";
  }
  const createExpenseGroup=onCall(options,async request=>{
    const {uid}=identity(request);
    const name=typeof request.data?.name==="string"?request.data.name.trim():"";
    const currency=request.data?.currency;
    if(name.length<2||name.length>60||!currencies.has(currency))
      throw reject("invalid-argument","Enter a group name and supported currency.");
    const invite=randomBytes(7).toString("hex").toUpperCase();
    const count=db.collection("groupCounts").doc(uid);
    await db.runTransaction(async tx=>{
      const [usage,lock]=await tx.getAll(count,db.collection("accountDeletions").doc(uid));
      if(lock.exists)throw reject("permission-denied","This account is being deleted.");
      if((usage.get("count")??0)>=15)throw reject("resource-exhausted","This account can create up to 15 groups.");
      tx.create(groups.doc(invite),{name,currency,owner:uid,memberIds:[uid],labels:{[uid]:nickname(request)},balances:{[uid]:0},createdAt:FieldValue.serverTimestamp(),totalMinor:0});
      tx.set(count,{count:FieldValue.increment(1)},{merge:true});
    });
    return {invite};
  });
  const joinExpenseGroup=onCall(options,async request=>{
    const {uid}=identity(request);
    const invite=await db.runTransaction(async tx=>{
      const {ref,group}=await checked(tx,uid,request.data?.invite);
      if(group.memberIds.includes(uid))return ref.id;
      if(group.memberIds.length>=20)throw reject("resource-exhausted","This group is full.");
      tx.update(ref,{memberIds:[...group.memberIds,uid],labels:{...group.labels,[uid]:nickname(request)},balances:{...group.balances,[uid]:0}});
      return ref.id;
    });
    return {invite};
  });
  const addSharedExpense=onCall(options,async request=>{
    const {uid}=identity(request);
    const {invite,requestId,title,payer,amountMinor,members,mode,allocations}=request.data||{};
    if(typeof requestId!=="string"||!idPattern.test(requestId)||typeof title!=="string"||title.trim().length<1||title.trim().length>80)throw reject("invalid-argument","Enter an expense title and unique request ID.");
    let shares;
    try{shares=split(amountMinor,members,mode,allocations);}catch(e){throw reject("invalid-argument",e.message);}
    return db.runTransaction(async tx=>{
      const {ref,group}=await checked(tx,uid,invite);
      const roster=new Set(group.memberIds);
      if(!roster.has(uid)||!roster.has(payer)||members.some(m=>!roster.has(m)))throw reject("permission-denied","Only group members can participate.");
      const expense=ref.collection("expenses").doc(uid+"-"+requestId);
      if((await tx.get(expense)).exists)return {id:expense.id};
      const all={...group.balances};
      all[payer]=(all[payer]||0)+amountMinor;
      for(const [m,n] of Object.entries(shares))all[m]=(all[m]||0)-n;
      const total=(group.totalMinor||0)+amountMinor;
      if(!Number.isSafeInteger(total)||total>1e15)throw reject("resource-exhausted","This group reached its total limit.");
      tx.create(expense,{title:title.trim(),payer,amountMinor,shares,createdBy:uid,createdAt:FieldValue.serverTimestamp()});
      tx.update(ref,{balances:all,totalMinor:total});
      return {id:expense.id};
    });
  });
  const settleGroupBalance=onCall(options,async request=>{
    const {uid}=identity(request);
    const {invite,requestId,to,amountMinor}=request.data||{};
    if(typeof requestId!=="string"||!idPattern.test(requestId)||typeof to!=="string"||!Number.isInteger(amountMinor)||amountMinor<1||amountMinor>1e12||uid===to)
      throw reject("invalid-argument","Enter a valid settlement amount and recipient.");
    return db.runTransaction(async tx=>{
      const {ref,group}=await checked(tx,uid,invite);
      if(!group.memberIds.includes(uid)||!group.memberIds.includes(to))throw reject("permission-denied","Only group members can record a settlement.");
      const settlement=ref.collection("settlements").doc(uid+"-"+requestId);
      if((await tx.get(settlement)).exists)return {id:settlement.id};
      const bal=group.balances;
      if(amountMinor>-(bal[uid]||0)||amountMinor>(bal[to]||0))throw reject("failed-precondition","The settlement exceeds the current balances.");
      tx.create(settlement,{from:uid,to,amountMinor,createdAt:FieldValue.serverTimestamp()});
      tx.update(ref,{balances:{...bal,[uid]:bal[uid]+amountMinor,[to]:bal[to]-amountMinor}});
      return {id:settlement.id};
    });
  });
  return {createExpenseGroup,joinExpenseGroup,addSharedExpense,settleGroupBalance};
}
module.exports={endpoints};
