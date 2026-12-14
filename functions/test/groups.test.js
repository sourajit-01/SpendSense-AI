const {test}=require("node:test");
const assert=require("node:assert/strict");
const {split}=require("../group_math");
test("equal split preserves rounding deterministically",()=>{
 assert.deepEqual(split(100,["c","b","a"],"equal"),{a:34,b:33,c:33});
});
test("percentage and custom splits stay precise at large amounts",()=>{
 const shares=split(999999999999,["x","y"],"percent",{x:9999,y:1});
 assert.equal(shares.x+shares.y,999999999999);
 assert.deepEqual(split(100,["x","y"],"custom",{x:70,y:30}),{x:70,y:30});
 assert.throws(()=>split(100,["x","y"],"custom",{x:70,y:20}));
 assert.throws(()=>split(100,["x","y"],"percent",{x:3000,y:6000}));
 assert.throws(()=>split(100,["x","x"],"equal"));
});
