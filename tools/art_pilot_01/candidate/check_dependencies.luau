--!strict
local Gate=require("./DependencyGate")
local callbacks:{[string]:(boolean)->()}={}
local clock:{()->()}={}
local outcome:{boolean}={}
local g=Gate.new(function(uri,done)callbacks[uri]=done;return nil end,
    function(_,f)table.insert(clock,f);return function()end end,3)
local set={meshes={robot="m"},channels={color="c",normal="n",shared="n"}}
local function done(ok:boolean)table.insert(outcome,ok)end
g.load(set,done);callbacks.m(true);callbacks.c(true);assert(#outcome==0);clock[1]();assert(outcome[1]==false)
local stale=callbacks.n;g.load(set,done);stale(true);callbacks.c(false);assert(outcome[2]==false)
g.load(set,done);callbacks.n(true);callbacks.n(true);callbacks.m(true);assert(#outcome==2);callbacks.c(true);assert(outcome[3] and #outcome==3)
g.load(set,done);g.cancel();callbacks.m(false);assert(#outcome==3)
print("PASS mesh/image dependency deduplication, timeout, failure, stale callback, successful retry and cancellation")
