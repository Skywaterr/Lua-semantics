// The configuration, and the operations on it that the rest builds on:
// tables, locals, output, errors.

requires "lua-literal.k"

module LUA-CONFIG
  imports LUA-LITERAL
  imports K-LOCATIONS
  imports K-IO

  syntax KItem ::= "#init" | #chunk(Block)

  // <env>     Name |-> Loc for the locals in scope
  // <store>   Loc |-> Val; upvalues (M3) share a Loc
  // <callStack> the active calls, innermost first, as #frame(function,
  //           tail calls it replaced, current line, call expression);
  //           library functions get a frame too (line -1). The call
  //           expression (.K if called from outside Lua code) names the
  //           function in error messages. Globals are looked up in the
  //           innermost Lua function's environment (see #genv)
  // <threadEnv> the thread's global table (getfenv(0); what library
  //           functions see)
  // <strMeta> the metatable shared by all strings
  // <varargs> the current function's `...` values
  // <funcs>   Id |-> #fun(...) for every closure created (see LUA-FUNCTION)
  // <epoch>   bumped whenever a local may outlive its block (closure
  //           creation, coroutine switches); see #restoreEnv in LUA-EVAL
  // <tables>  Id |-> #tbl(fields, array size, metatable); fields is a
  //           Val |-> Val map without nil values
  // <rand>    glibc random() state for math.random (empty until first use)
  // <iters>   Id |-> state of each string.gmatch iterator
  // <coroutines> Id |-> #co(status, saved continuation, env, varargs,
  //           call stack) for every coroutine (see LUA-COROUTINE)
  // <curCo>   the running coroutine, -1 for the main thread
  // <fdefs>   closure Id |-> #fdef(linedefined, lastlinedefined)
  // <hook>    the debug hook (debug.sethook); <inHook> while it runs, so
  //           that hooks do not fire inside it
  // <nCcalls> nested calls made through C (metamethods, pcall, library
  //           callbacks, iterators: luaD_call in 5.1), at most 200; the
  //           main chunk runs at 2 (lua_cpcall, then lua_pcall), a
  //           coroutine body at 1
  // <args>    the script name, which becomes arg[0] (M4)
  // krun exits with <exit-code>: 1 until <k> empties, so a stuck run or an
  // error fails.
  configuration
    <lua>
      <k> #init ~> #chunk($PGM:Block) </k>
      <env> .Map </env>
      <callStack> .List </callStack>
      <threadEnv> tref(0) </threadEnv>
      <strMeta> tref(6) </strMeta>
      <varargs> .List </varargs>
      <store> .Map </store>
      <nextLoc> 0 </nextLoc>
      <epoch> 0 </epoch>
      <tables> .Map </tables>
      <nextTable> 0 </nextTable>
      <funcs> .Map </funcs>
      <rand> .List </rand>
      <iters> .Map </iters>
      <coroutines> .Map </coroutines>
      <curCo> -1 </curCo>
      <nextCo> 0 </nextCo>
      <fdefs> .Map </fdefs>
      <hook> #noHook </hook>
      <inHook> false </inHook>
      <nCcalls> 2 </nCcalls>
      <nextFn> 0 </nextFn>
      <args> $ARGS:String </args>
      <output stream="stdout"> .List </output>
      <errors> .List </errors>
      <exit-code exit=""> 1 </exit-code>
    </lua>

  rule <k> .K </k> <exit-code> 1 => 0 </exit-code>

  // ---------------------------------------------------------- results
  // #vals is the result of a call or of a multi-value expression list.
  syntax KItem ::= #vals(List)

  // ----------------------------------------------------------- errors
  // An error is #throw(value): it drops <k> up to the nearest #catch (left
  // by pcall/xpcall), which restores the environment, varargs and call
  // stack. Uncaught, it stops the program with "lua: msg" in <errors> (K
  // offers no stderr stream; klua prints the final configuration of a
  // failed run, and the exit code is 1).
  //
  // Messages get a "chunk:line: " prefix as in Lua 5.1:
  //   #rtError(msg)  luaG_runerror: the running function's line, if it is
  //                  a Lua function (an operator, indexing, a call ...)
  //   #error(msg)    luaL_error, raised by a library function: the line of
  //                  its caller (luaL_where(L, 1))
  syntax KItem ::= #error(String) | #rtError(String) | #throw(Val) | #halted(Val)
                 | #catch(Map, List, List, Val, Int) | #caught(Val, Val) | "#xpres"
                 // the end of a resumed coroutine's continuation: its id, and
                 // the resumer's coroutine, env, varargs, call stack, nCcalls
                 | #coBoundary(Int, Int, Map, List, List, Int)

  // A call made through C (luaD_call): it counts towards the 200 nested C
  // calls ("C stack overflow"), and yields cannot cross it (#cRet).
  syntax KItem ::= #cCall(Val, List, K) | "#cRet"
  rule <k> #cCall(F, Args, E) => #applyE(F, Args, E) ~> #cRet ...</k> <nCcalls> N => N +Int 1 </nCcalls>
    requires N +Int 1 <Int 200
  rule <k> #cCall(_, _, _) => #rtError("C stack overflow") ...</k> <nCcalls> N </nCcalls>
    requires N +Int 1 >=Int 200
  rule <k> #vals(R) ~> #cRet => #vals(R) ...</k> <nCcalls> N => N -Int 1 </nCcalls>
  rule <k> #rtError(M) => #throw(#where(#level(S, 0), Src) +String M) ...</k>
       <callStack> S </callStack> <args> Src </args>
  rule <k> #error(M) => #throw(#where(#level(S, 1), Src) +String M) ...</k>
       <callStack> S </callStack> <args> Src </args>

  rule <k> #throw(V) ~> #catch(Env, VA, St, H, NC) => #caught(V, H) ...</k>
       <env> _ => Env </env> <varargs> _ => VA </varargs> <callStack> _ => St </callStack>
       <nCcalls> _ => NC </nCcalls>
  rule <k> #throw(_) ~> (I:KItem => .K) ...</k> requires notBool isCatchItem(I)
  rule <k> #throw(V) => #write(2, "lua: " +String #errMsg(V) +String "\n") ~> #halted(V) </k>
       <errors> ... .List => ListItem("lua: " +String #errMsg(V) +String "\n") </errors>
  // pcall: (false, error); xpcall: (false, handler(error)). A normal
  // return gives (true, results...).
  rule <k> #caught(V, nil) => #vals(ListItem(false) ListItem(V)) ...</k>
  rule <k> #caught(V, H) => #cCall(H, ListItem(V), .K) ~> #first ~> #xpres ...</k> requires H =/=K nil
  rule <k> V:Val ~> #xpres => #vals(ListItem(false) ListItem(V)) ...</k>
  rule <k> #vals(L) ~> #catch(_, _, _, _, _) => #vals(ListItem(true) L) ...</k>

  syntax Bool ::= isCatchItem(KItem) [function, total]
  rule isCatchItem(#catch(_, _, _, _, _)) => true
  rule isCatchItem(#coBoundary(_, _, _, _, _, _)) => true
  rule isCatchItem(_) => false [owise]

  syntax String ::= #errMsg(Val) [function, total]
  rule #errMsg(S:String) => S
  rule #errMsg(F:Float) => #num2str(F)
  rule #errMsg(_) => "(error object is not a string)" [owise]

  // "chunk:line: " for a Lua frame with a known line, else "".
  syntax String ::= #where(LevelRes, String) [function, total]
  rule #where(#lvlFrame(#frame(closure(_), _, L, _)), Src) => #chunkid(Src) +String ":" +String Int2String(L) +String ": "
    requires L >Int 0
  rule #where(_, _) => "" [owise]

  // luaO_chunkid for "@file": the name, or "..." and its last 52 bytes.
  syntax String ::= #chunkid(String) [function, total]
  rule #chunkid(S) => "..." +String substrString(S, lengthString(S) -Int 52, lengthString(S)) requires lengthString(S) >Int 52
  rule #chunkid(S) => S [owise]

  // Stack levels, as lua_getstack counts them: 0 is the innermost frame;
  // a frame that replaced N tail calls stands for N more (lost) levels.
  syntax LevelRes ::= #lvlFrame(Frame) | "#lvlLost" | "#lvlInvalid"
  syntax LevelRes ::= #level(List, Int) [function, total]
  rule #level(ListItem(F:Frame) _, 0) => #lvlFrame(F)
  rule #level(ListItem(#frame(_, T, _, _)) Rest, L) => #level(Rest, L -Int 1 -Int T) requires L >Int 0
  rule #level(_, L) => #lvlLost requires L <Int 0
  rule #level(_, _) => #lvlInvalid [owise]

  // ----------------------------------------------------------- output
  syntax KItem ::= #output(String)
  rule <k> #output(S) => .K ...</k> <output> ... .List => ListItem(S) </output>

  // ----------------------------------------------------------- locals
  syntax KItem ::= #bind(Name, Val)
  rule <k> #bind(X, V) => .K ...</k>
       <env> E => E [ X <- L ] </env>
       <store> S => S [ L <- V ] </store>
       <nextLoc> L => L +Int 1 </nextLoc>

  // ----------------------------------------------------------- tables
  // Keys: 0 and -0 are the same key. nil and NaN cannot be keys.
  syntax Val ::= #normKey(Val) [function, total]
  rule #normKey(F:Float) => 0.0 requires F ==Float 0.0
  rule #normKey(K) => K [owise]

  syntax Val ::= #rawget(Map, Val) [function, total]
               | #lookup(Map, Val) [function, total]
  rule #rawget(M, K) => #lookup(M, #normKey(K))
  rule #lookup(M, K) => {M [ K ]}:>Val requires K in_keys(M)
  rule #lookup(_, _) => nil [owise]

  syntax Map ::= #rawset(Map, Val, Val) [function, total]
  rule #rawset(M, K, nil) => M [ #normKey(K) <- undef ]
  rule #rawset(M, K, V) => M [ #normKey(K) <- V ] [owise]

  syntax Bool ::= #isNaNVal(Val) [function, total]
  rule #isNaNVal(F:Float) => isNaN(F)
  rule #isNaNVal(_) => false [owise]

  // A table: its fields, the size Lua 5.1 would give its array part (only
  // a constructor sets it; see #border), and its metatable (M6).
  syntax TableData ::= #tbl(Map, Int, Val)

  // ----------------------------------------------------------- functions
  // A closure's data: parameters, vararg?, needs the `arg` table?, body,
  // captured Name |-> Loc map, environment table. See LUA-FUNCTION.
  syntax FunInfo ::= #fun(List, Bool, Bool, Block, Map, Val)
  syntax FunDef ::= #fdef(Int, Int)

  // ----------------------------------------------------------- hooks
  // #hookEv(event, line or nil) calls the hook if its mask asks for the
  // event ("c": call, "r": return and tail return, "l": line) and no hook
  // is running (lua's allowhook). The hook gets (event, line).
  syntax HookState ::= "#noHook" | #hook(Val, String, Int)
  syntax KItem ::= #hookEv(String, Val) | "#hookDone"
  rule <k> #hookEv(Ev, Ln) => #cCall(H, ListItem(Ev) ListItem(Ln), .K) ~> #discard ~> #hookDone ...</k>
       <hook> #hook(H, M, _) </hook> <inHook> false => true </inHook>
    requires #maskHas(M, Ev)
  rule <k> #hookEv(_, _) => .K ...</k> [owise]
  rule <k> #hookDone => .K ...</k> <inHook> _ => false </inHook>
  syntax Bool ::= #maskHas(String, String) [function, total]
  rule #maskHas(M, "call") => findString(M, "c", 0) >=Int 0
  rule #maskHas(M, "return") => findString(M, "r", 0) >=Int 0
  rule #maskHas(M, "tail return") => findString(M, "r", 0) >=Int 0
  rule #maskHas(M, "line") => findString(M, "l", 0) >=Int 0
  rule #maskHas(_, _) => false [owise]
  syntax Frame ::= #frame(Val, Int, Int, K)

  // The environment globals are read from and written to: the innermost
  // Lua function's (its current one, so setfenv takes effect at once).
  // Calling a value (LUA-EVAL, LUA-FUNCTION give the rules); library
  // functions' rules match #applyB, which runs inside their frame.
  // #applyE also carries the call expression (see <callStack>).
  syntax KItem ::= #apply(Val, List) | #applyE(Val, List, K) | #applyB(Val, List) | "#first" | "#discard"
  rule <k> #apply(F, Args) => #applyE(F, Args, .K) ...</k>

  // luaL_argerror: "bad argument #N to 'name' (msg)", where the name comes
  // from the call site ('?' if there is none, e.g. a call from pcall). For
  // a method call the self argument does not count.
  syntax KItem ::= #badArg(Int, String)
  rule <k> #badArg(N, Msg) => #error(#badArgMsg(N, Msg, E)) ...</k>
       <callStack> ListItem(#frame(_, _, _, E)) ... </callStack>
  syntax String ::= #badArgMsg(Int, String, K) [function, total]
  rule #badArgMsg(1, Msg, #site(#method(Name), _)) => "calling '" +String Name +String "' on bad self (" +String Msg +String ")"
  rule #badArgMsg(N, Msg, #site(#method(Name), _)) => "bad argument #" +String Int2String(N -Int 1) +String " to '" +String Name +String "' (" +String Msg +String ")"
    requires N =/=Int 1
  rule #badArgMsg(N, Msg, E) => "bad argument #" +String Int2String(N) +String " to '" +String #callName(E) +String "' (" +String Msg +String ")" [owise]

  // A call expression together with the caller's locals when the call was
  // made, which is what getobjname looks at (debug.getinfo's namewhat).
  syntax KItem ::= #site(K, Map)

  // The name getfuncname would find for a call expression.
  syntax KItem ::= #method(String) | "#forgen"
  syntax String ::= #callName(K) [function, total]
  rule #callName(#site(E, _)) => #callName(E)
  rule #callName(X:Name) => Name2String(X)
  rule #callName(_:NPrefix . N:Name) => Name2String(N)
  rule #callName(_:PPrefix . N:Name) => Name2String(N)
  rule #callName(_:NPrefix [ S:LString ]) => #decodeLString(LString2String(S))
  rule #callName(_:PPrefix [ S:LString ]) => #decodeLString(LString2String(S))
  rule #callName(( E:Exp ):PPrefix) => #callName(E)
  rule #callName(#method(N)) => N
  rule #callName(#forgen) => "(for generator)"
  rule #callName(_) => "?" [owise]

  syntax KItem ::= "#genv"
  rule <k> #genv => G ...</k>
       <callStack> ListItem(#frame(closure(I), _, _, _)) ... </callStack>
       <funcs> ... I |-> #fun(_, _, _, _, _, G) ... </funcs>
  rule <k> #genv => G ...</k> <callStack> S </callStack> <threadEnv> G </threadEnv>
    requires notBool #topIsClosure(S)
  syntax Bool ::= #topIsClosure(List) [function, total]
  rule #topIsClosure(ListItem(#frame(closure(_), _, _, _)) _) => true
  rule #topIsClosure(_) => false [owise]

  // ----------------------------------------------------------- metatables
  // The metatable of a value: tables have their own, strings share
  // <strMeta>, other values have none.
  syntax KItem ::= #metaOf(Val) | #getTM(Val, String) | #tmK(String) | #tmFrom(Val, String)
  rule <k> #metaOf(tref(T)) => Mt ...</k> <tables> ... T |-> #tbl(_, _, Mt) ... </tables>
  rule <k> #metaOf(_:String) => SM ...</k> <strMeta> SM </strMeta>
  rule <k> #metaOf(V) => nil ...</k> requires notBool (isTRef(V) orBool isString(V) orBool isUdata(V))
  // A metamethod: the event's field in the metatable, read raw.
  rule <k> #getTM(V, E) => #metaOf(V) ~> #tmK(E) ...</k>
  rule <k> Mt:Val ~> #tmK(E) => #tmFrom(Mt, E) ...</k>
  rule <k> #tmFrom(tref(M), E) => #rawget(F, E) ...</k> <tables> ... M |-> #tbl(F, _, _) ... </tables>
  rule <k> #tmFrom(V, _) => nil ...</k> requires notBool isTRef(V)

  // ----------------------------------------------------------- t[k]
  // luaV_gettable: a raw hit, else __index (a function is called with
  // (t, k); anything else is indexed in turn), at most 100 levels deep.
  syntax KItem ::= #index(Val, Val) | #gettable(Val, Val, Int) | #gtRaw(Val, Val, Int) | #gtTM(Val, Val, Int, Bool)
  // fast path: a field that is present
  rule <k> #index(tref(T), K) => #rawget(M, K) ...</k> <tables> ... T |-> #tbl(M, _, _) ... </tables>
    requires #rawget(M, K) =/=K nil [priority(40)]
  rule <k> #index(T, K) => #gettable(T, K, 0) ...</k>
  rule <k> #gettable(_, _, C) => #rtError("loop in gettable") ...</k> requires C >=Int 100
  rule <k> #gettable(tref(T), K, C) => #rawget(M, K) ~> #gtRaw(tref(T), K, C) ...</k>
       <tables> ... T |-> #tbl(M, _, _) ... </tables>
    requires C <Int 100
  rule <k> #gettable(V, K, C) => #getTM(V, "__index") ~> #gtTM(V, K, C, false) ...</k>
    requires C <Int 100 andBool notBool isTRef(V)
  rule <k> V:Val ~> #gtRaw(_, _, _) => V ...</k> requires V =/=K nil
  rule <k> nil ~> #gtRaw(T, K, C) => #getTM(T, "__index") ~> #gtTM(T, K, C, true) ...</k>
  rule <k> nil ~> #gtTM(_, _, _, true) => nil ...</k>
  rule <k> nil ~> #gtTM(V, _, _, false) => #rtError("attempt to index a " +String #type(V) +String " value") ...</k>
  rule <k> H:Val ~> #gtTM(V, K, _, _) => #cCall(H, ListItem(V) ListItem(K), .K) ~> #first ...</k>
    requires #type(H) ==String "function"
  rule <k> H:Val ~> #gtTM(_, K, C, _) => #gettable(H, K, C +Int 1) ...</k>
    requires H =/=K nil andBool #type(H) =/=String "function"

  // ----------------------------------------------------------- t[k] = v
  // luaV_settable: a raw store if the key is present or there is no
  // __newindex; else __newindex (a function is called with (t, k, v);
  // anything else is assigned to in turn).
  syntax KItem ::= #setIndex(Val, Val, Val) | #settable(Val, Val, Val, Int) | #stTM(Val, Val, Val, Int, Bool)
                 | #rawsetT(Int, Val, Val)
  rule <k> #setIndex(T, K, V) => #settable(T, K, V, 0) ...</k>
  rule <k> #settable(_, _, _, C) => #rtError("loop in settable") ...</k> requires C >=Int 100
  rule <k> #settable(tref(T), K, V, C) => #rawsetT(T, K, V) ...</k>
       <tables> ... T |-> #tbl(M, _, Mt) ... </tables>
    requires C <Int 100 andBool (#rawget(M, K) =/=K nil orBool Mt ==K nil)
  rule <k> #settable(tref(T), K, V, C) => #getTM(tref(T), "__newindex") ~> #stTM(tref(T), K, V, C, true) ...</k>
       <tables> ... T |-> #tbl(M, _, Mt) ... </tables>
    requires C <Int 100 andBool #rawget(M, K) ==K nil andBool Mt =/=K nil
  rule <k> #settable(T, K, V, C) => #getTM(T, "__newindex") ~> #stTM(T, K, V, C, false) ...</k>
    requires C <Int 100 andBool notBool isTRef(T)
  rule <k> nil ~> #stTM(tref(T), K, V, _, true) => #rawsetT(T, K, V) ...</k>
  rule <k> nil ~> #stTM(T, _, _, _, false) => #rtError("attempt to index a " +String #type(T) +String " value") ...</k>
  rule <k> H:Val ~> #stTM(T, K, V, _, _) => #cCall(H, ListItem(T) ListItem(K) ListItem(V), .K) ~> #discard ...</k>
    requires #type(H) ==String "function"
  rule <k> H:Val ~> #stTM(_, K, V, C, _) => #settable(H, K, V, C +Int 1) ...</k>
    requires H =/=K nil andBool #type(H) =/=String "function"

  // rawset, with the key checks.
  rule <k> #rawsetT(_, nil, _) => #rtError("table index is nil") ...</k>
  rule <k> #rawsetT(_, K, _) => #rtError("table index is NaN") ...</k> requires #isNaNVal(K)
  rule <k> #rawsetT(T, K, V) => .K ...</k>
       <tables> ... T |-> #tbl((M => #rawset(M, K, V)), _, _) ... </tables>
    requires K =/=K nil andBool notBool #isNaNVal(K)

  syntax KItem ::= #newTable(Map) | #newTableN(Map, Int)

  rule <k> #newTable(M) => #newTableN(M, 0) ...</k>
  rule <k> #newTableN(M, A) => tref(N) ...</k>
       <tables> Ts => Ts [ N <- #tbl(M, A, nil) ] </tables>
       <nextTable> N => N +Int 1 </nextTable>

  // Length of a table: a border, found as ltable.c luaH_getn does. With an
  // array part of size A whose last slot is nil, binary search inside it;
  // otherwise unbound_search from A: double j while t[j] ~= nil, then binary
  // search. Only constructors size the array part here (Lua's rehash, which
  // can resize it on insertion, is not modelled), so tables with holes may
  // get a different border than in lua; for sequences it is always n.
  syntax Int ::= #border(Map, Int) [function, total]
               | #unbound(Map, Int, Int) [function, total]
               | #binsearch(Map, Int, Int) [function, total]
  rule #border(M, A) => #binsearch(M, 0, A)
    requires A >Int 0 andBool #rawget(M, Int2Float(A, 53, 11)) ==K nil
  rule #border(M, A) => #unbound(M, A, A +Int 1) [owise]

  syntax Float ::= #lenF(Map, Int) [function, total]
  rule #lenF(M, A) => Int2Float(#border(M, A), 53, 11)
  rule #unbound(M, _, J) => #unbound(M, J, J *Int 2) requires #rawget(M, Int2Float(J, 53, 11)) =/=K nil
  rule #unbound(M, I, J) => #binsearch(M, I, J) [owise]
  rule #binsearch(M, I, J) => #binsearch(M, I, (I +Int J) /Int 2)
    requires J -Int I >Int 1 andBool #rawget(M, Int2Float((I +Int J) /Int 2, 53, 11)) ==K nil
  rule #binsearch(M, I, J) => #binsearch(M, (I +Int J) /Int 2, J)
    requires J -Int I >Int 1 andBool #rawget(M, Int2Float((I +Int J) /Int 2, 53, 11)) =/=K nil
  rule #binsearch(_, I, _) => I [owise]
endmodule
