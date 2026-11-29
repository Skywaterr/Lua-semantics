// The os and io libraries (loslib.c, liolib.c), as far as K's I/O hooks
// support them:
//   os: time, date, clock, getenv, exit, difftime, setlocale. Local time is
//       taken to be UTC; os.clock has no CPU clock to read and returns 0.
//   io: write, read and lines on the standard streams, and the file handles
//       io.stdin, io.stdout, io.stderr with their methods. Opening other
//       files (io.open) is not supported, nor are os.remove, os.rename,
//       os.tmpname and os.execute.
// stdout goes through <output>, like print, so the two stay in order;
// stderr is written directly.

requires "lua-debug.k"

module LUA-OS
  imports LUA-DEBUG
  imports K-IO

  // ============================================================ io
  syntax Map ::= "#ioLib" [function, total]
  rule #ioLib =>
         "close"  |-> builtin("io.close")  "flush"  |-> builtin("io.flush")
         "input"  |-> builtin("io.input")  "lines"  |-> builtin("io.lines")
         "open"   |-> builtin("io.open")   "output" |-> builtin("io.output")
         "read"   |-> builtin("io.read")   "type"   |-> builtin("io.type")
         "write"  |-> builtin("io.write")
         "stdin"  |-> file(0) "stdout" |-> file(1) "stderr" |-> file(2)

  // Table 10: the methods of file handles, which is also their metatable.
  syntax Map ::= "#fileLib" [function, total]
  rule #fileLib =>
         "__index" |-> tref(10)
         "close"   |-> builtin("file.close")   "flush" |-> builtin("file.flush")
         "lines"   |-> builtin("file.lines")   "read"  |-> builtin("file.read")
         "seek"    |-> builtin("file.seek")    "setvbuf" |-> builtin("file.setvbuf")
         "write"   |-> builtin("file.write")

  rule <k> #metaOf(file(_)) => tref(10) ...</k>

  // write: strings and numbers (%.14g); returns true, as in 5.1.
  syntax KItem ::= #fwrite(Int, List, Int) | #emit(Int, String)
  rule <k> #applyB(builtin("io.write"), Args) => #fwrite(1, Args, 1) ...</k>
  rule <k> #applyB(builtin("file.write"), ListItem(file(F)) Args) => #fwrite(F, Args, 1) ...</k>
  rule <k> #fwrite(_, .List, _) => #vals(ListItem(true)) ...</k>
  rule <k> #fwrite(F, ListItem(V:Val) L, N) => #emit(F, #str(V)) ~> #fwrite(F, L, N +Int 1) ...</k>
    requires #isStrArg(V)
  rule <k> #fwrite(_, ListItem(V:Val) _, N) => #badArg(N, "string expected, got " +String #type(V)) ...</k>
    requires notBool #isStrArg(V)
  rule <k> #emit(1, S) => #output(S) ...</k>
  rule <k> #emit(F, S) => #write(F, S) ...</k> requires F =/=Int 1

  // read(formats...): "*l" (a line, the default), "*n" (a number; here:
  // the next whitespace-separated token), "*a" (everything), or a byte
  // count. Reading stops at the first format that fails (nil).
  syntax KItem ::= #fread(Int, List, List)
                 | #rdLine(Int, String) | #rdLine2(Int, IOInt, String)
                 | #rdAll(Int, String) | #rdAll2(Int, IOString, String)
                 | #rdTok(Int, String) | #rdTok2(Int, IOInt, String)
                 | #rdNum(String) | #rdThen(Int, List, List)
  rule <k> #applyB(builtin("io.read"), Args) => #fread(0, #readFmts(Args), .List) ...</k>
  rule <k> #applyB(builtin("file.read"), ListItem(file(F)) Args) => #fread(F, #readFmts(Args), .List) ...</k>
  syntax List ::= #readFmts(List) [function, total]
  rule #readFmts(.List) => ListItem("*l")
  rule #readFmts(L) => L [owise]

  rule <k> #fread(_, .List, Acc) => #vals(Acc) ...</k>
  rule <k> #fread(F, ListItem(Fmt:Val) Rest, Acc) => #readOne(F, Fmt) ~> #rdThen(F, Rest, Acc) ...</k>
  rule <k> V:Val ~> #rdThen(F, Rest, Acc) => #fread(F, Rest, Acc ListItem(V)) ...</k> requires V =/=K nil
  rule <k> nil ~> #rdThen(_, _, Acc) => #vals(Acc ListItem(nil)) ...</k>

  syntax KItem ::= #readOne(Int, Val)
  rule <k> #readOne(F, S:String) => #rdLine(F, "") ...</k> requires #startsWith(S, "*l")
  rule <k> #readOne(F, S:String) => #rdAll(F, "") ...</k> requires #startsWith(S, "*a")
  rule <k> #readOne(F, S:String) => #rdTok(F, "") ...</k> requires #startsWith(S, "*n")
  rule <k> #readOne(F, N:Float) => #rdN(#read(F, #truncInt(N)), #truncInt(N)) ...</k>
  rule <k> #readOne(_, V) => #badArg(1, "invalid format") ...</k>
    requires notBool (isFloat(V) orBool (isString(V) andBool (#startsWith({V}:>String, "*l")
              orBool #startsWith({V}:>String, "*a") orBool #startsWith({V}:>String, "*n"))))

  rule <k> #rdLine(F, Acc) => #rdLine2(F, #getc(F), Acc) ...</k>
  rule <k> #rdLine2(_, 10, Acc) => Acc ...</k>
  rule <k> #rdLine2(F, C:Int, Acc) => #rdLine(F, Acc +String chrChar(C)) ...</k> requires C =/=Int 10
  rule <k> #rdLine2(_, _:IOError, Acc) => #if Acc ==String "" #then nil #else Acc #fi ...</k>

  rule <k> #rdAll(F, Acc) => #rdAll2(F, #read(F, 65536), Acc) ...</k>
  rule <k> #rdAll2(_, "", Acc) => Acc ...</k>
  rule <k> #rdAll2(F, S:String, Acc) => #rdAll(F, Acc +String S) ...</k> requires S =/=String ""
  rule <k> #rdAll2(_, _:IOError, Acc) => Acc ...</k>

  // skip leading whitespace, then read up to the next whitespace
  rule <k> #rdTok(F, Acc) => #rdTok2(F, #getc(F), Acc) ...</k>
  rule <k> #rdTok2(F, C:Int, "") => #rdTok(F, "") ...</k> requires #isSpace(chrChar(C))
  rule <k> #rdTok2(_, C:Int, Acc) => #rdNum(Acc) ...</k> requires #isSpace(chrChar(C)) andBool Acc =/=String ""
  rule <k> #rdTok2(F, C:Int, Acc) => #rdTok(F, Acc +String chrChar(C)) ...</k> requires notBool #isSpace(chrChar(C))
  rule <k> #rdTok2(_, _:IOError, Acc) => #rdNum(Acc) ...</k>
  rule <k> #rdNum(S) => #str2num(S) ...</k>

  syntax KItem ::= #rdN(IOString, Int)
  rule <k> #rdN(S:String, N) => #if S ==String "" andBool N >Int 0 #then nil #else S #fi ...</k>
  rule <k> #rdN(_:IOError, _) => nil ...</k>

  // lines(): an iterator over the lines of stdin
  rule <k> #applyB(builtin("io.lines"), .List) => #vals(ListItem(builtin("io.lines.iter"))) ...</k>
  rule <k> #applyB(builtin("io.lines"), ListItem(_) _) => #vals(ListItem(nil) ListItem("io.lines(filename) is not supported")) ...</k>
  rule <k> #applyB(builtin("io.lines.iter"), _) => #rdLine(0, "") ~> #toVals ...</k>
  rule <k> #applyB(builtin("file.lines"), ListItem(file(F)) _) => #vals(ListItem(builtin("file.lines.iter." +String Int2String(F)))) ...</k>
  rule <k> #applyB(builtin(N), _) => #rdLine(String2Int(substrString(N, 16, lengthString(N))), "") ~> #toVals ...</k>
    requires #startsWith(N, "file.lines.iter.")

  rule <k> #applyB(builtin("io.output"), _) => #vals(ListItem(file(1))) ...</k>
  rule <k> #applyB(builtin("io.input"), _) => #vals(ListItem(file(0))) ...</k>
  rule <k> #applyB(builtin("io.type"), ListItem(file(_)) _) => #vals(ListItem("file")) ...</k>
  rule <k> #applyB(builtin("io.type"), ListItem(V:Val) _) => #vals(ListItem(nil)) ...</k> requires notBool isUdata(V)
  rule <k> #applyB(builtin(N), _) => #vals(ListItem(true)) ...</k>
    requires N ==String "io.close" orBool N ==String "io.flush" orBool N ==String "file.close"
      orBool N ==String "file.flush" orBool N ==String "file.setvbuf"
  rule <k> #applyB(builtin("file.seek"), _) => #vals(ListItem(nil) ListItem("seek is not supported")) ...</k>
  rule <k> #applyB(builtin("io.open"), ListItem(Nm:Val) _)
        => #vals(ListItem(nil) ListItem(#str(Nm) +String ": io.open is not supported") ListItem(0.0)) ...</k>

  // ============================================================ os
  syntax Map ::= "#osLib" [function, total]
  rule #osLib =>
         "clock"  |-> builtin("os.clock")  "date"     |-> builtin("os.date")
         "difftime" |-> builtin("os.difftime") "exit" |-> builtin("os.exit")
         "getenv" |-> builtin("os.getenv") "setlocale" |-> builtin("os.setlocale")
         "time"   |-> builtin("os.time")

  rule <k> #applyB(builtin("os.clock"), _) => #vals(ListItem(0.0)) ...</k>
  rule <k> #applyB(builtin("os.difftime"), ListItem(A:Val) Rest) => #vals(ListItem({#tonumber(A)}:>Float -Float #optF(#head(Rest)))) ...</k>
    requires isFloat(#tonumber(A))
  syntax Float ::= #optF(Val) [function, total]
  rule #optF(V) => {#tonumber(V)}:>Float requires isFloat(#tonumber(V))
  rule #optF(_) => 0.0 [owise]

  // (K's #getenv hook never returns on this backend, so ask printenv.)
  rule <k> #applyB(builtin("os.getenv"), ListItem(N:Val) _) => #envVal(#system("printenv " +String #shellQuote(#str(N)))) ...</k>
    requires #isStrArg(N)
  syntax KItem ::= #envVal(KItem)
  rule <k> #envVal(#systemResult(0, Out, _)) => #vals(ListItem(#chomp(Out))) ...</k>
  rule <k> #envVal(_) => #vals(ListItem(nil)) ...</k> [owise]
  syntax String ::= #chomp(String) [function, total] | #shellQuote(String) [function, total]
  rule #chomp(S) => substrString(S, 0, lengthString(S) -Int 1) requires #endsWith(S, "\n")
  rule #chomp(S) => S [owise]
  rule #shellQuote(S) => "'" +String replaceAll(S, "'", "'\\''") +String "'"

  rule <k> #applyB(builtin("os.setlocale"), Args) => #vals(ListItem(#if #head(Args) ==K nil orBool #head(Args) ==K "C" orBool #head(Args) ==K "" #then "C" #else nil #fi)) ...</k>

  // exit([code]): stop now with that status (true: 0, false: 1).
  syntax KItem ::= "#exited"
  rule <k> #applyB(builtin("os.exit"), Args) ~> _ => #exited </k>
       <exit-code> _ => #exitCode(#head(Args)) </exit-code>
  syntax Int ::= #exitCode(Val) [function, total]
  rule #exitCode(F:Float) => #truncInt(F)
  rule #exitCode(false) => 1
  rule #exitCode(_) => 0 [owise]

  // time([t]): now, or the time of a date table (year, month, day required;
  // hour 12, min 0, sec 0 by default), as UTC seconds since the epoch.
  rule <k> #applyB(builtin("os.time"), .List) => #vals(ListItem(Int2Float(#time(), 53, 11))) ...</k>
  rule <k> #applyB(builtin("os.time"), ListItem(nil) _) => #vals(ListItem(Int2Float(#time(), 53, 11))) ...</k>
  rule <k> #applyB(builtin("os.time"), ListItem(tref(T)) _) => #timeOf(M) ...</k>
       <tables> ... T |-> #tbl(M, _, _) ... </tables>
  syntax KItem ::= #timeOf(Map)
  rule <k> #timeOf(M) => #vals(ListItem(Int2Float(
             #daysFromCivil(#field(M, "year", 0), #field(M, "month", 0), 1) *Int 86400
             +Int (#field(M, "day", 0) -Int 1) *Int 86400
             +Int #field(M, "hour", 12) *Int 3600 +Int #field(M, "min", 0) *Int 60 +Int #field(M, "sec", 0), 53, 11))) ...</k>
    requires #hasField(M, "day") andBool #hasField(M, "month") andBool #hasField(M, "year")
  rule <k> #timeOf(M) => #error("field '" +String #firstMissing(M) +String "' missing in date table") ...</k> [owise]
  syntax Int ::= #field(Map, String, Int) [function, total]
  rule #field(M, K, _) => #truncInt({#tonumber(#rawget(M, K))}:>Float) requires isFloat(#tonumber(#rawget(M, K)))
  rule #field(_, _, D) => D [owise]
  syntax Bool ::= #hasField(Map, String) [function, total]
  rule #hasField(M, K) => isFloat(#tonumber(#rawget(M, K)))
  syntax String ::= #firstMissing(Map) [function, total]
  rule #firstMissing(M) => "day" requires notBool #hasField(M, "day")
  rule #firstMissing(M) => "month" requires #hasField(M, "day") andBool notBool #hasField(M, "month")
  rule #firstMissing(_) => "year" [owise]

  // Days since 1970-01-01 of a proleptic Gregorian date (months may be out
  // of range, as mktime allows), and back (Howard Hinnant's algorithms).
  syntax Int ::= #daysFromCivil(Int, Int, Int) [function, total]
  rule #daysFromCivil(Y, M, D) => #dfc(Y +Int (M -Int 1) divInt 12, (M -Int 1) modInt 12 +Int 1, D)
  syntax Int ::= #dfc(Int, Int, Int) [function, total]
  rule #dfc(Y0, M, D) => #dfc2(#if M <=Int 2 #then Y0 -Int 1 #else Y0 #fi, M, D)
  syntax Int ::= #dfc2(Int, Int, Int) [function, total]
  rule #dfc2(Y, M, D) => (Y divInt 400) *Int 146097
                         +Int (Y modInt 400) *Int 365 +Int (Y modInt 400) /Int 4 -Int (Y modInt 400) /Int 100
                         +Int (153 *Int (#if M >Int 2 #then M -Int 3 #else M +Int 9 #fi) +Int 2) /Int 5 +Int D -Int 1
                         -Int 719468

  // #civil(days) = #ymd(year, month, day)
  syntax Ymd ::= #ymd(Int, Int, Int)
  syntax Ymd ::= #civil(Int) [function, total] | #civil2(Int, Int) [function, total]
  rule #civil(Z) => #civil2((Z +Int 719468) divInt 146097, (Z +Int 719468) modInt 146097)
  rule #civil2(Era, Doe) => #civil3(Era, Doe, (Doe -Int Doe /Int 1460 +Int Doe /Int 36524 -Int Doe /Int 146096) /Int 365)
  syntax Ymd ::= #civil3(Int, Int, Int) [function, total]
  rule #civil3(Era, Doe, Yoe) => #civil4(Yoe +Int Era *Int 400, Doe -Int (365 *Int Yoe +Int Yoe /Int 4 -Int Yoe /Int 100))
  syntax Ymd ::= #civil4(Int, Int) [function, total]
  rule #civil4(Y, Doy) => #civil5(Y, Doy, (5 *Int Doy +Int 2) /Int 153)
  syntax Ymd ::= #civil5(Int, Int, Int) [function, total]
  rule #civil5(Y, Doy, Mp) => #ymd(#if Mp >=Int 10 #then Y +Int 1 #else Y #fi,
                                    #if Mp <Int 10 #then Mp +Int 3 #else Mp -Int 9 #fi,
                                    Doy -Int (153 *Int Mp +Int 2) /Int 5 +Int 1)

  // date([format = "%c" [, time]]): "*t" gives a table; a leading "!"
  // means UTC (which is also the local time here).
  rule <k> #applyB(builtin("os.date"), ListItem(F) ListItem(T:Float) _) => #date(#dateFmt(F), #truncInt(T)) ...</k>
  rule <k> #applyB(builtin("os.date"), Args) => #date(#dateFmt(#head(Args)), #time()) ...</k>
    requires notBool isFloat(#head(#tail(Args)))
  syntax String ::= #dateFmt(KItem) [function, total]
  rule #dateFmt(S:String) => #if #startsWith(S, "!") #then substrString(S, 1, lengthString(S)) #else S #fi
  rule #dateFmt(_) => "%c" [owise]
  syntax KItem ::= #date(String, Int)
  rule <k> #date(Fmt, T) => #dateTable(T) ...</k> requires #startsWith(Fmt, "*t")
  rule <k> #date(Fmt, T) => #vals(ListItem(#strftime(Fmt, 0, T, ""))) ...</k> requires notBool #startsWith(Fmt, "*t")

  syntax KItem ::= #dateTable(Int)
  rule <k> #dateTable(T) => #newTable(
             "year" |-> #ik(#yOf(#civil(T divInt 86400))) "month" |-> #ik(#mOf(#civil(T divInt 86400)))
             "day" |-> #ik(#dOf(#civil(T divInt 86400))) "hour" |-> #ik((T modInt 86400) /Int 3600)
             "min" |-> #ik((T modInt 3600) /Int 60) "sec" |-> #ik(T modInt 60)
             "wday" |-> #ik(#wday(T) +Int 1) "yday" |-> #ik(#yday(T)) "isdst" |-> false) ~> #toVals ...</k>

  syntax Int ::= #yOf(Ymd) [function, total] | #mOf(Ymd) [function, total] | #dOf(Ymd) [function, total]
  rule #yOf(#ymd(Y, _, _)) => Y
  rule #mOf(#ymd(_, M, _)) => M
  rule #dOf(#ymd(_, _, D)) => D
  syntax Int ::= #wday(Int) [function, total] | #yday(Int) [function, total]
  rule #wday(T) => (T divInt 86400 +Int 4) modInt 7      // 1970-01-01 was a Thursday; 0 = Sunday
  rule #yday(T) => T divInt 86400 -Int #daysFromCivil(#yOf(#civil(T divInt 86400)), 1, 1) +Int 1

  // strftime in the C locale (a common subset of conversions).
  syntax String ::= #strftime(String, Int, Int, String) [function, total]
  rule #strftime(F, I, _, Acc) => Acc requires I >=Int lengthString(F)
  rule #strftime(F, I, T, Acc) => #strftime(F, I +Int 2, T, Acc +String #conv(#charAt(F, I +Int 1), T))
    requires I <Int lengthString(F) andBool #charAt(F, I) ==String "%" andBool I +Int 1 <Int lengthString(F)
  rule #strftime(F, I, T, Acc) => #strftime(F, I +Int 1, T, Acc +String #charAt(F, I)) [owise]

  syntax String ::= #conv(String, Int) [function, total]
  rule #conv("Y", T) => Int2String(#yOf(#civil(T divInt 86400)))
  rule #conv("y", T) => #pad2(#yOf(#civil(T divInt 86400)) modInt 100)
  rule #conv("m", T) => #pad2(#mOf(#civil(T divInt 86400)))
  rule #conv("d", T) => #pad2(#dOf(#civil(T divInt 86400)))
  rule #conv("e", T) => #if #dOf(#civil(T divInt 86400)) <Int 10 #then " " #else "" #fi +String Int2String(#dOf(#civil(T divInt 86400)))
  rule #conv("H", T) => #pad2((T modInt 86400) /Int 3600)
  rule #conv("I", T) => #pad2(#hour12((T modInt 86400) /Int 3600))
  rule #conv("M", T) => #pad2((T modInt 3600) /Int 60)
  rule #conv("S", T) => #pad2(T modInt 60)
  rule #conv("p", T) => #if (T modInt 86400) /Int 3600 <Int 12 #then "AM" #else "PM" #fi
  rule #conv("j", T) => #rep("0", 3 -Int lengthString(Int2String(#yday(T)))) +String Int2String(#yday(T))
  rule #conv("w", T) => Int2String(#wday(T))
  rule #conv("a", T) => substrString(#dayName(#wday(T)), 0, 3)
  rule #conv("A", T) => #dayName(#wday(T))
  rule #conv("b", T) => substrString(#monthName(#mOf(#civil(T divInt 86400))), 0, 3)
  rule #conv("B", T) => #monthName(#mOf(#civil(T divInt 86400)))
  rule #conv("c", T) => #strftime("%a %b %e %H:%M:%S %Y", 0, T, "")
  rule #conv("x", T) => #strftime("%m/%d/%y", 0, T, "")
  rule #conv("X", T) => #strftime("%H:%M:%S", 0, T, "")
  rule #conv("Z", _) => "UTC"
  rule #conv("%", _) => "%"
  rule #conv(C, _) => "%" +String C [owise]

  syntax Int ::= #hour12(Int) [function, total]
  rule #hour12(H) => #if H modInt 12 ==Int 0 #then 12 #else H modInt 12 #fi
  syntax String ::= #dayName(Int) [function, total] | #monthName(Int) [function, total]
  rule #dayName(0) => "Sunday"    rule #dayName(1) => "Monday"   rule #dayName(2) => "Tuesday"
  rule #dayName(3) => "Wednesday" rule #dayName(4) => "Thursday" rule #dayName(5) => "Friday"
  rule #dayName(_) => "Saturday" [owise]
  rule #monthName(1) => "January"   rule #monthName(2) => "February" rule #monthName(3) => "March"
  rule #monthName(4) => "April"     rule #monthName(5) => "May"      rule #monthName(6) => "June"
  rule #monthName(7) => "July"      rule #monthName(8) => "August"   rule #monthName(9) => "September"
  rule #monthName(10) => "October"  rule #monthName(11) => "November"
  rule #monthName(_) => "December" [owise]
endmodule
