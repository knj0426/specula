---- MODULE Counter ----
(*
  code/counter.cpp 를 보고 만든 TLA+ 모델.

  대응 관계:
    변수 counter      <->  code/counter.cpp:11  "static int counter = 0;"
    변수 local[p]     <->  code/counter.cpp:14  "int local = counter;" 의 지역변수 local
    액션 Read(p)      <->  code/counter.cpp:14  "int local = counter;"           (READ)
    액션 Write(p)     <->  code/counter.cpp:19  "counter = local + 1;"           (WRITE)

  코드에서 Read와 Write 사이에 sleep(5ms)이 있어서 그 사이에 다른 스레드가
  끼어들 수 있다 -- 이 모델에서도 Read(p)와 Write(p)를 별개의 액션으로 두어
  그 "끼어들 수 있음"을 그대로 표현한다.
*)
EXTENDS Integers, TLC

CONSTANT NumProcs   \* code/counter.cpp의 N=3 에 대응

VARIABLES counter, pc, local

Procs == 1..NumProcs
vars == <<counter, pc, local>>

Init ==
    /\ counter = 0
    /\ pc = [p \in Procs |-> "Read"]
    /\ local = [p \in Procs |-> 0]

\* counter.cpp:14  "int local = counter;"
Read(p) ==
    /\ pc[p] = "Read"
    /\ local' = [local EXCEPT ![p] = counter]
    /\ pc' = [pc EXCEPT ![p] = "Write"]
    /\ UNCHANGED counter

\* counter.cpp:19  "counter = local + 1;"
Write(p) ==
    /\ pc[p] = "Write"
    /\ counter' = local[p] + 1
    /\ pc' = [pc EXCEPT ![p] = "Done"]
    /\ UNCHANGED local

Next == \E p \in Procs : Read(p) \/ Write(p)

Spec == Init /\ [][Next]_vars

AllDone == \A p \in Procs : pc[p] = "Done"

(*
  CounterCorrect -- 코드가 아니라 아래 세 증거로부터 도출한 불변조건이다
  (Specula 논문 §3.1의 "근거 강제(lineage)" 원칙을 흉내낸 것):

    증거 1 (문서, docs/DESIGN.md):
      "2단계는 정확히 NumWorkers개의 워커가 전부 완료를 보고한 뒤에만
       시작되어야 한다."
    증거 2 (이슈, docs/ISSUE-42.md):
      "doneCount가 NumWorkers보다 적은 상태에서 2단계가 시작되어
       워커 결과가 누락됨" -- 이 불변조건이 실제로 위반될 수 있음을
      프로덕션에서 관찰했다는 보고.
    증거 3 (테스트, code/test_counter.cpp):
      assert 대신 아래처럼 명시적으로 체크:
        "doneCount != NumWorkers 이면 FAIL" (증거 1의 요구사항을 코드로 인코딩)

  코드(counter.cpp) 자체만 봐서는 이 불변조건이 나올 근거가 없다 --
  코드는 "지금 무엇을 하는지"만 보여주지 "무엇을 해야 하는지"는 말해주지
  않기 때문이다. AllDone(모든 프로세스가 끝남)은 위 세 증거가 공통으로
  가리키는 "2단계 진입 시점"에 대응시킨 것이다.
*)
CounterCorrect == AllDone => counter = NumProcs
====
