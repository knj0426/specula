---- MODULE CounterFixed ----
(*
  code/counter.cpp 의 수정된 버전을 보고 만든 모델.

  대응 관계:
    액션 Increment(p)  <->  code/counter.cpp:15  "counter.fetch_add(1)"
      (하드웨어 원자적 read-modify-write 명령 하나 -- Read와 Write가 더 이상
      분리된 두 단계가 아니라 하나의 스텝으로 합쳐졌다)
*)
EXTENDS Integers, TLC

CONSTANT NumProcs

VARIABLES counter, pc

Procs == 1..NumProcs
vars == <<counter, pc>>

Init ==
    /\ counter = 0
    /\ pc = [p \in Procs |-> "Ready"]

\* counter.cpp:15  "counter.fetch_add(1)" -- 원자적 스텝, 중간에 끼어들 수 없다
Increment(p) ==
    /\ pc[p] = "Ready"
    /\ counter' = counter + 1
    /\ pc' = [pc EXCEPT ![p] = "Done"]

Next == \E p \in Procs : Increment(p)

Spec == Init /\ [][Next]_vars

AllDone == \A p \in Procs : pc[p] = "Done"

CounterCorrect == AllDone => counter = NumProcs
====
