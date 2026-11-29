// The debug library (ldblib.c on top of ldebug.c): getinfo, sethook,
// gethook, traceback, getmetatable/setmetatable, getfenv/setfenv,
// getregistry. Locals and upvalues (getlocal, getupvalue, ...) are not
// modelled: <env> maps names to locations without the slot order lua's
// API exposes.

requires "lua-coroutine.k"

module LUA-DEBUG
  imports LUA-COROUTINE

  syntax Map ::= "#debugLib" [function, total]
  rule #debugLib =>
         "getfenv"      |-> builtin("getfenv")        "gethook"      |-> builtin("debug.gethook")
         "getinfo"      |-> builtin("debug.getinfo")  "getmetatable" |-> builtin("debug.getmetatable")
         "getregistry"  |-> builtin("debug.getregistry")
         "setfenv"      |-> builtin("setfenv")        "sethook"      |-> builtin("debug.sethook")
         "setmetatable" |-> builtin("debug.setmetatable") "traceback" |-> builtin("debug.traceback")

  // ============================================================ getinfo
  // getinfo([thread,] f | level [, what = "flnSu"]): a table with the
  // fields `what` asks for; nil for a level beyond the stack. Level 0 is
  // getinfo itself.
  rule <k> #applyB(builtin("debug.getinfo"), ListItem(_:Thread) Rest) => #applyB(builtin("debug.getinfo"), Rest) ...</k>
  rule <k> #applyB(builtin("debug.getinfo"), ListItem(F:Val) Rest) => #info(#infoFn(F), #infoWhat(Rest)) ...</k>
    requires #type(F) ==String "function"
  rule <k> #applyB(builtin("debug.getinfo"), ListItem(N:Val) Rest)
        => #infoLevel(Stack, #truncInt({#tonumber(N)}:>Float), #infoWhat(Rest)) ...</k>
       <callStack> Stack </callStack>
    requires isFloat(#tonumber(N))
  rule <k> #applyB(builtin("debug.getinfo"), Args) => #badArg(1, "function or level expected") ...</k>
    requires notBool (size(Args) >Int 0 andBool (#type(#head(Args)) ==String "function" orBool isFloat(#tonumber(#head(Args)))
                      orBool isThread(#head(Args))))

  syntax String ::= #infoWhat(List) [function, total]
  rule #infoWhat(ListItem(S:String) _) => S
  rule #infoWhat(_) => "flnSu" [owise]

  // What getinfo knows about an activation or a function:
  //   #ai(function, current line, name, namewhat, lost tail call?)
  syntax ActInfo ::= #ai(Val, Int, Val, String, Bool)
  syntax ActInfo ::= #infoFn(Val) [function, total]
  rule #infoFn(F) => #ai(F, -1, nil, "", false)

  // The frame at a level, its name from the caller's call expression.
  syntax KItem ::= #infoLevel(List, Int, String) | #info(ActInfo, String) | #infoName(Frame, List, String)
  rule <k> #infoLevel(Stack, N, What) => #infoAt(#levelIdx(Stack, N, 0), Stack, What) ...</k>
  syntax KItem ::= #infoAt(Int, List, String)
  rule <k> #infoAt(-1, _, _) => #vals(ListItem(nil)) ...</k>
  rule <k> #infoAt(-2, _, What) => #info(#ai(nil, -1, "", "", true), What) ...</k>
  rule <k> #infoAt(I, Stack, What) => #infoName({Stack [ I ]}:>Frame, range(Stack, I +Int 1, 0), What) ...</k>
    requires I >=Int 0

  // A frame that replaced tail calls has no name; otherwise the name and
  // its kind (getobjname) come from the call expression and the caller.
  rule <k> #infoName(#frame(F, T, L, _), _, What) => #info(#ai(F, L, nil, "", false), What) ...</k>
    requires T >Int 0
  rule <k> #infoName(#frame(F, 0, L, E), Callers, What)
        => #nameKind(E, Callers) ~> #infoNamed(F, L, #callNameOrNil(E), What) ...</k>
  syntax KItem ::= #infoNamed(Val, Int, Val, String)
  rule <k> NW:String ~> #infoNamed(F, L, Nm, What) => #info(#ai(F, L, Nm, NW, false), What) ...</k>

  // Index of the frame at a level (lua_getstack); -1: no such level,
  // -2: a lost tail call.
  syntax Int ::= #levelIdx(List, Int, Int) [function, total]
  rule #levelIdx(_, N, _) => -2 requires N <Int 0
  rule #levelIdx(L, N, I) => -1 requires N >=Int 0 andBool I >=Int size(L)
  rule #levelIdx(L, 0, I) => I requires I <Int size(L)
  rule #levelIdx(L, N, I) => #levelIdx(L, N -Int 1 -Int #tailsOf({L [ I ]}:>Frame), I +Int 1)
    requires I <Int size(L) andBool N >Int 0
  syntax Int ::= #tailsOf(Frame) [function, total]
  rule #tailsOf(#frame(_, T, _, _)) => T

  syntax Val ::= #callNameOrNil(K) [function, total]
  rule #callNameOrNil(E) => #callName(E) requires #hasCallName(E)
  rule #callNameOrNil(_) => nil [owise]
  syntax Bool ::= #hasCallName(K) [function, total]
  rule #hasCallName(#site(E, _)) => #hasCallName(E)
  rule #hasCallName(_:Name) => true
  rule #hasCallName(_:NPrefix . _:Name) => true
  rule #hasCallName(_:PPrefix . _:Name) => true
  rule #hasCallName(_:NPrefix [ _ ]) => true
  rule #hasCallName(_:PPrefix [ _ ]) => true
  rule #hasCallName(( E:Exp ):PPrefix) => #hasCallName(E)
  rule #hasCallName(#method(_)) => true
  rule #hasCallName(#forgen) => true
  rule #hasCallName(_) => false [owise]

  // namewhat: "global", "local", "upvalue" (the calling closure captured
  // the variable), "field", "method", or "" without a name.
  syntax KItem ::= #nameKind(K, List)
  rule <k> #nameKind(#site(X:Name, Env), _) => "global" ...</k> requires notBool X in_keys(Env)
  rule <k> #nameKind(#site(X:Name, Env), ListItem(#frame(closure(I), _, _, _)) _)
        => #if X in_keys(CEnv) andBool CEnv [ X ] ==K Env [ X ] #then "upvalue" #else "local" #fi ...</k>
       <funcs> ... I |-> #fun(_, _, _, _, CEnv, _) ... </funcs>
    requires X in_keys(Env)
  rule <k> #nameKind(#site(( E:Exp ):PPrefix, Env), Cs) => #nameKind(#site(E, Env), Cs) ...</k>
  rule <k> #nameKind(#site(#method(_), _), _) => "method" ...</k>
  rule <k> #nameKind(#site(#forgen, _), _) => "local" ...</k>
  rule <k> #nameKind(#site(E, _), _) => "field" ...</k>
    requires #hasCallName(E) andBool notBool (isName(E) orBool isParenExp(E) orBool E ==K #forgen orBool isMethodK(E))
  rule <k> #nameKind(_, _) => "" ...</k> [owise]
  syntax Bool ::= isParenExp(K) [function, total] | isMethodK(K) [function, total]
  rule isParenExp(( _:Exp ):PPrefix) => true
  rule isParenExp(_) => false [owise]
  rule isMethodK(#method(_)) => true
  rule isMethodK(_) => false [owise]

  // The result table.
  rule <k> #info(#ai(F, L, Nm, NW, Lost), What) => #newTable(#infoFields(F, L, Nm, NW, Lost, What, D, Src)) ~> #toVals ...</k>
       <fdefs> D </fdefs> <args> Src </args>

  syntax Map ::= #infoFields(Val, Int, Val, String, Bool, String, Map, String) [function, total]
  rule #infoFields(F, L, Nm, NW, Lost, What, D, Src) =>
         #ifMap(findString(What, "S", 0) >=Int 0, #infoS(F, Lost, D, Src))
         #ifMap(findString(What, "l", 0) >=Int 0, "currentline" |-> #ik(#if Lost orBool notBool isClosureVal(F) #then -1 #else L #fi))
         #ifMap(findString(What, "u", 0) >=Int 0, "nups" |-> 0.0)
         #ifMap(findString(What, "n", 0) >=Int 0, #rawset(#rawset(.Map, "name", Nm), "namewhat", NW))
         #ifMap(findString(What, "f", 0) >=Int 0, #rawset(.Map, "func", F))
  syntax Map ::= #ifMap(Bool, Map) [function, total]
  rule #ifMap(true, M) => M
  rule #ifMap(false, _) => .Map

  // source, short_src, what, linedefined, lastlinedefined
  syntax Map ::= #infoS(Val, Bool, Map, String) [function, total]
  rule #infoS(_, true, _, _) => "source" |-> "=(tail call)" "short_src" |-> "(tail call)" "what" |-> "tail"
                                "linedefined" |-> -1.0 "lastlinedefined" |-> -1.0
  rule #infoS(closure(I), false, D, Src) => "source" |-> "@" +String Src "short_src" |-> #chunkid(Src)
         "what" |-> #if #defLine(D, I) ==Int 0 #then "main" #else "Lua" #fi
         "linedefined" |-> #ik(#defLine(D, I)) "lastlinedefined" |-> #ik(#lastLine(D, I))
  rule #infoS(_, _, _, _) => "source" |-> "=[C]" "short_src" |-> "[C]" "what" |-> "C"
                             "linedefined" |-> -1.0 "lastlinedefined" |-> -1.0 [owise]
  syntax Int ::= #defLine(Map, Int) [function, total] | #lastLine(Map, Int) [function, total]
  rule #defLine(D, I) => #fdef1({D [ I ]}:>FunDef) requires I in_keys(D)
  rule #defLine(_, _) => 0 [owise]
  rule #lastLine(D, I) => #fdef2({D [ I ]}:>FunDef) requires I in_keys(D)
  rule #lastLine(_, _) => 0 [owise]
  syntax Int ::= #fdef1(FunDef) [function, total] | #fdef2(FunDef) [function, total]
  rule #fdef1(#fdef(A, _)) => A
  rule #fdef2(#fdef(_, B)) => B

  // ============================================================ hooks
  // sethook([thread,] f, mask [, count]); sethook() removes the hook.
  // Count hooks (instruction counts) are not modelled.
  rule <k> #applyB(builtin("debug.sethook"), ListItem(_:Thread) Rest) => #applyB(builtin("debug.sethook"), Rest) ...</k>
  rule <k> #applyB(builtin("debug.sethook"), ListItem(H:Val) Rest) => #vals(.List) ...</k>
       <hook> _ => #hook(H, #str(#head(Rest)), #optInt(#head(#tail(Rest)), 0)) </hook>
    requires #type(H) ==String "function"
  rule <k> #applyB(builtin("debug.sethook"), Args) => #vals(.List) ...</k>
       <hook> _ => #noHook </hook>
    requires size(Args) ==Int 0 orBool #head(Args) ==K nil
  // gethook(): hook, mask ("c", "r", "l" in that order), count
  rule <k> #applyB(builtin("debug.gethook"), _) => #vals(ListItem(H) ListItem(#normMask(M)) ListItem(#ik(C))) ...</k>
       <hook> #hook(H, M, C) </hook>
  rule <k> #applyB(builtin("debug.gethook"), _) => #vals(ListItem(nil) ListItem("") ListItem(0.0)) ...</k>
       <hook> #noHook </hook>
  syntax String ::= #normMask(String) [function, total]
  rule #normMask(M) => #if findString(M, "c", 0) >=Int 0 #then "c" #else "" #fi
               +String #if findString(M, "r", 0) >=Int 0 #then "r" #else "" #fi
               +String #if findString(M, "l", 0) >=Int 0 #then "l" #else "" #fi

  // ============================================================ traceback
  // traceback([msg [, level = 1]]) in ldblib.c's format: the first 12
  // levels, "...", and the last 10.
  rule <k> #applyB(builtin("debug.traceback"), ListItem(_:Thread) Rest) => #applyB(builtin("debug.traceback"), Rest) ...</k>
  rule <k> #applyB(builtin("debug.traceback"), ListItem(M:Val) _) => #vals(ListItem(M)) ...</k>
    requires M =/=K nil andBool notBool #isStrArg(M)
  rule <k> #applyB(builtin("debug.traceback"), Args)
        => #tb(Stack, #optInt(#head(#tail(Args)), 1), #if #head(Args) ==K nil #then "" #else #str(#head(Args)) +String "\n" #fi
                                                       +String "stack traceback:", true) ...</k>
       <callStack> Stack </callStack>
    requires #head(Args) ==K nil orBool #isStrArg(#head(Args))

  // #tb(stack, level, text so far, in the first part)
  syntax KItem ::= #tb(List, Int, String, Bool) | #tbLine(List, Int, Int, String, Bool)
  rule <k> #tb(S, L, Acc, _) => #vals(ListItem(Acc)) ...</k> requires #levelIdx(S, L, 0) ==Int -1
  rule <k> #tb(S, L, Acc, true) => #tb(S, #lastLevels(S, L +Int 1), Acc +String "\n\t...", false) ...</k>
    requires #levelIdx(S, L, 0) =/=Int -1 andBool L +Int 1 >Int 12 andBool #levelIdx(S, L +Int 1 +Int 10, 0) =/=Int -1
  rule <k> #tb(S, L, Acc, First) => #tbLine(S, L, #levelIdx(S, L, 0), Acc, First andBool L +Int 1 <=Int 12) ...</k> [owise]
  // Level L + 10 still exists: skip to the last 10 levels.
  syntax Int ::= #lastLevels(List, Int) [function, total]
  rule #lastLevels(S, L) => #lastLevels(S, L +Int 1) requires #levelIdx(S, L +Int 10, 0) =/=Int -1
  rule #lastLevels(_, L) => L [owise]

  rule <k> #tbLine(S, L, -2, Acc, First) => #tb(S, L +Int 1, Acc +String "\n\t(tail call): ?", First) ...</k>
  rule <k> #tbLine(S, L, I, Acc, First) => #infoName({S [ I ]}:>Frame, range(S, I +Int 1, 0), "Snl") ~> #tbFrom(S, L, Acc, First) ...</k>
    requires I >=Int 0
  syntax KItem ::= #tbFrom(List, Int, String, Bool)
  rule <k> #info(#ai(F, Ln, Nm, NW, _), _) ~> #tbFrom(S, L, Acc, First)
        => #tb(S, L +Int 1, Acc +String "\n\t" +String #tbWhere(F, Ln, Src) +String #tbName(F, Nm, NW, D, Src), First) ...</k>
       <fdefs> D </fdefs> <args> Src </args>
    [priority(40)]
  syntax String ::= #tbWhere(Val, Int, String) [function, total] | #tbName(Val, Val, String, Map, String) [function, total]
  rule #tbWhere(closure(_), Ln, Src) => #chunkid(Src) +String ":" +String #if Ln >Int 0 #then Int2String(Ln) +String ":" #else "" #fi
  rule #tbWhere(_, _, _) => "[C]:" [owise]
  rule #tbName(_, Nm:String, NW, _, _) => " in function '" +String Nm +String "'" requires NW =/=String ""
  rule #tbName(closure(I), Nm, NW, D, _) => " in main chunk"
    requires notBool (isString(Nm) andBool NW =/=String "") andBool #defLine(D, I) ==Int 0
  rule #tbName(closure(I), Nm, NW, D, Src) => " in function <" +String #chunkid(Src) +String ":" +String Int2String(#defLine(D, I)) +String ">"
    requires notBool (isString(Nm) andBool NW =/=String "") andBool #defLine(D, I) =/=Int 0
  rule #tbName(F, Nm, NW, _, _) => " ?"
    requires notBool (isString(Nm) andBool NW =/=String "") andBool notBool isClosureVal(F)

  // ============================================================ the rest
  // getmetatable / setmetatable without __metatable protection; strings
  // share one metatable, other non-table types have none.
  rule <k> #applyB(builtin("debug.getmetatable"), ListItem(V:Val) _) => #metaOf(V) ~> #toVals ...</k>
  rule <k> #applyB(builtin("debug.setmetatable"), ListItem(tref(T)) ListItem(MT:Val) _) => #vals(ListItem(true)) ...</k>
       <tables> ... T |-> #tbl(_, _, (_ => MT)) ... </tables>
    requires MT ==K nil orBool isTRef(MT)
  rule <k> #applyB(builtin("debug.setmetatable"), ListItem(_:String) ListItem(MT:Val) _) => #vals(ListItem(true)) ...</k>
       <strMeta> _ => MT </strMeta>
    requires MT ==K nil orBool isTRef(MT)
  rule <k> #applyB(builtin("debug.getregistry"), _) => #vals(ListItem(tref(9))) ...</k>
endmodule
