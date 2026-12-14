"use strict";
function split(amount, members, mode, allocations){
  if(!Number.isInteger(amount)||amount<1||amount>1e12)throw Error("Enter a valid positive amount.");
  if(!Array.isArray(members)||members.length<2||members.length>20||new Set(members).size!==members.length)throw Error("Pick two to twenty different members.");
  const ordered=[...members].sort();
  if(!allocations||typeof allocations!=="object"||Array.isArray(allocations))allocations={};
  let weights;
  switch(mode){
    case "equal":weights=ordered.map(()=>1);break;
    case "percent":
      weights=ordered.map(uid=>allocations[uid]);
      if(weights.some(n=>!Number.isInteger(n)||n<0||n>10000)||weights.reduce((a,b)=>a+b,0)!==10000)throw Error("Percentages must total 100%.");
      break;
    case "custom": {
      const values=ordered.map(uid=>allocations[uid]);
      if(values.some(n=>!Number.isInteger(n)||n<0||n>amount)||values.reduce((a,b)=>a+b,0)!==amount)throw Error("Custom amounts must equal the expense total.");
      return Object.fromEntries(ordered.map((uid,i)=>[uid,values[i]]));
    }
    default:throw Error("Choose equal, percentage, or custom splitting.");
  }
  const denominator=BigInt(weights.reduce((a,b)=>a+b,0));
  const rounded=ordered.map((uid,i)=>{
    const product=BigInt(amount)*BigInt(weights[i]);
    return {uid,minor:Number(product/denominator),rem:product%denominator};
  });
  let left=amount-rounded.reduce((a,b)=>a+b.minor,0);
  rounded.sort((a,b)=>a.rem===b.rem?a.uid.localeCompare(b.uid):a.rem>b.rem?-1:1);
  for(const row of rounded) if(left-->0) row.minor++;
  return Object.fromEntries(rounded.map(r=>[r.uid,r.minor]));
}
module.exports={split};
