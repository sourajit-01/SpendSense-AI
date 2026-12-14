"use strict";
const {test}=require("node:test");
const assert=require("node:assert/strict");
const {normalizePayload,providerText}=require("../input");
const sample = {question:"How much on rent?",currency:"INR",totals:{incomeMinor:200000,expenseMinor:75000,balanceMinor:-1200},categoryTotals:{Rent:42000,Groceries:33000}};
test("preserves integer minor units and makes currency scale explicit",()=>{
  assert.deepEqual(normalizePayload(sample).totals,sample.totals);
  assert.equal(normalizePayload(sample).minorUnitsPerMajor,100);
  assert.equal(normalizePayload({...sample,currency:"JPY"}).minorUnitsPerMajor,1);
});
test("no raw records or user-specific category labels are returned",()=>{
  const payload=normalizePayload({...sample,
    question:"Check myname@example.com and 12345678901",
    receipts:["hidden"],totals:{...sample.totals,fullName:"hidden"},
    categoryTotals:{"Tom’s prescription":4000,"school of Tom":3000,Rent:40000}});
  assert.deepEqual(payload.categoryTotals,{other:7000,rent:40000});
  assert.equal(Object.hasOwn(payload,"receipts"),false);
  assert.equal(Object.hasOwn(payload.totals,"fullName"),false);
  assert.doesNotMatch(JSON.stringify(payload),/Tom|myname|12345678901/);
});
test("ignores estimates that are not integer minor units and rejects invalid payloads",()=>{
  assert.deepEqual(normalizePayload({...sample,totals:{incomeMinor:1.2,balanceMinor:Infinity},categoryTotals:{rent:-50}}).totals,{});
  assert.throws(()=>normalizePayload({...sample,currency:"NOT REAL"}),/currency/);
  assert.throws(()=>normalizePayload({...sample,question:"a".repeat(451)}),/question/i);
  assert.throws(()=>normalizePayload({...sample,categoryTotals:[]}),/category/i);
});
test("does not surface provider reasoning or emulated success payloads",()=>{
  assert.equal(providerText({}),"");
  assert.equal(providerText({candidates:[{content:{parts:[{thought:true,text:"not for client"},{text:"answer"}]}}]}),"answer");
});
