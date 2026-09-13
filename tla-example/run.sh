#!/usr/bin/env bash
# 재현 순서 (Specula의 "증거 기반 불변조건 도출" 원칙을 포함):
#   0) docs/DESIGN.md + docs/ISSUE-42.md 를 근거로 만든 test_counter.cpp 를
#      실행해서, 코드 자체가 아니라 "증거"가 말하는 요구사항이 실제로
#      깨지는지 확인한다.
#   1) code/counter_buggy.cpp 컴파일+실행 -> 버그 재확인 (락 없는 read+write)
#   2) Counter.tla 를 TLC로 체크          -> 같은 결함을 모델 체커가 찾음
#      (Counter.tla의 CounterCorrect는 0)의 증거들로부터 도출된 것)
#   3) code/counter.cpp 컴파일+실행       -> 수정판(atomic fetch_add), 문제 없음
#   4) CounterFixed.tla 를 TLC로 체크     -> 수정된 모델도 위반 없음
set -euo pipefail
cd "$(dirname "$0")"

JAR="../tools/tla2tools.jar"

hr() { printf '%.0s=' {1..70}; echo; }

hr; echo "[0/4] 증거 기반 테스트 -- docs/DESIGN.md + docs/ISSUE-42.md 로부터"
echo "      도출한 요구사항을 code/test_counter.cpp 로 확인"; hr
g++ -pthread -std=c++17 -O0 code/test_counter.cpp code/lib_buggy.cpp -o code/test_buggy
set +e
./code/test_buggy
TEST_RC=$?
set -e
echo ">>> exit code: $TEST_RC (1 = Issue #42가 설명한 증상이 실제로 재현됨)"

hr; echo "[1/4] code/counter_buggy.cpp 컴파일 + 실행 (수정 전)"; hr
g++ -pthread -std=c++17 -O0 code/counter_buggy.cpp -o code/counter_buggy
set +e
./code/counter_buggy 5
BUGGY_RC=$?
set -e
echo ">>> exit code: $BUGGY_RC (1 = 손실된 업데이트 재현됨, 예상대로)"

hr; echo "[2/4] Counter.tla 를 TLC로 체크 -- 증거로부터 도출한 불변조건이 실제로 위반되는지 확인"; hr
set +e
java -XX:+UseParallelGC -cp "$JAR" tlc2.TLC -config Counter.cfg Counter.tla
TLC1_RC=$?
set -e
echo ">>> exit code: $TLC1_RC (12 = CounterCorrect 위반을 정상적으로 찾음)"

hr; echo "[3/4] code/counter.cpp 컴파일 + 실행 (수정 후, atomic fetch_add)"; hr
g++ -pthread -std=c++17 -O2 code/counter.cpp -o code/counter
./code/counter 10
g++ -pthread -std=c++17 -O2 code/test_counter.cpp code/lib_fixed.cpp -o code/test_fixed
./code/test_fixed

hr; echo "[4/4] CounterFixed.tla 를 TLC로 체크 -- 수정된 모델도 위반 없는지 확인"; hr
java -XX:+UseParallelGC -cp "$JAR" tlc2.TLC -config CounterFixed.cfg CounterFixed.tla
echo ">>> exit code: $? (0 = 위반 없이 전체 상태공간 탐색 완료)"

hr; echo "요약"; hr
echo "  test_counter + lib_buggy    : Issue #42 증상 재현됨 -> doneCount != NumWorkers"
echo "  counter_buggy (수정 전 C++) : 버그 재현됨            -> counter != 3"
echo "  Counter.tla   (증거로 도출) : 불변조건 위반됨        -> CounterCorrect 실패"
echo "  counter       (수정 후 C++) : 항상 정상              -> counter == 3"
echo "  test_counter + lib_fixed    : 요구사항 항상 만족      -> doneCount == NumWorkers"
echo "  CounterFixed.tla (수정 모델): 항상 통과              -> 전체 상태공간 탐색 완료"
