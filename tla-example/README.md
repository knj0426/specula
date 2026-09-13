# 실전 예제 — 증거 수집 → C++ 코드 → TLA+ 모델링 → TLC로 결함 발견 → 수정 → 재검증

Specula 논문이 실제로 하는 일(§3.1~§3.4)의 순서를 그대로 손으로 따라간 예제입니다.

```
⓪ docs/DESIGN.md, docs/ISSUE-42.md, code/test_counter.cpp 작성
      (코드가 아니라 "이 시스템이 뭘 지켜야 하는가"에 대한 증거)
      ↓
① code/counter_buggy.cpp 작성 (락 없는 카운터 증가)
      ↓ 컴파일 + 실행
② 실제로 버그 재현 확인 (counter != 3, Issue #42의 증상과 일치)
      ↓ 이 코드를 보고 모델링
③ Counter.tla 작성 (코드의 각 줄을 액션으로, 불변조건은 ⓪의 증거로부터 도출)
      ↓ TLC 실행
④ TLC가 CounterCorrect 불변조건 위반을 찾음 (결함 확인)
      ↓ 코드 + 모델 둘 다 수정
⑤ code/counter.cpp (atomic fetch_add) / CounterFixed.tla (Increment 원자화)
      ↓ 재검증
⑥ C++ 전부 정상 + TLC 전체 상태공간 탐색, 위반 없음
```

## 왜 ⓪ 단계가 따로 있는가

`counter=0` `counter=1` `counter=2`... 코드를 아무리 들여다봐도, "몇 개 스레드가 끝나면
카운터가 몇이어야 하는가"라는 **정답은 코드 자신한테서 나오지 않습니다.** 코드는
"지금 무엇을 하는지"만 보여주지 "무엇을 해야 하는지"는 말해주지 않기 때문입니다
(버그가 있는 코드를 그대로 관찰하면, 그 버그까지 포함해서 "항상 참인" 성질만 나옵니다).

그래서 이번엔 Specula 논문 §3.1의 원칙("불변조건마다 코드/이슈/커밋 등 구체적 근거를
대야 한다")을 흉내내서, **먼저 이 시스템이 뭘 지켜야 하는지 알려주는 증거 세 개를
만들었습니다**:

| 증거 | 파일 | 무엇을 알려주는가 |
|---|---|---|
| 설계 문서 | `docs/DESIGN.md` | "2단계는 정확히 NumWorkers개의 워커가 전부 완료를 보고한 뒤에만 시작되어야 한다" |
| 이슈 리포트 | `docs/ISSUE-42.md` | "가끔 워커 결과가 최종 리포트에서 누락된다"는 프로덕션 증상 (원인 모른 채 관찰만 된 상태) |
| 테스트 | `code/test_counter.cpp` | 위 요구사항을 코드로 인코딩: `doneCount != NumWorkers`면 FAIL |

**중요한 점**: 이 세 파일 중 어디에도 "락을 걸어야 한다"거나 "이 구현은 이런 버그가 있다"는
말은 안 나옵니다. 그저 "이 시스템이 지켜야 할 규칙"만 서술합니다. `CounterCorrect`
불변조건은 이 증거들로부터 도출된 것이지, 코드를 보고 추측한 게 아닙니다 — 이게
Specula가 실제로 하는 것과 같은 순서입니다.

## 버그의 소재

`code/counter_buggy.cpp`(및 그 로직을 공유하는 `code/lib_buggy.cpp`)에서 여러 워커
스레드가 락 없이 공유 변수 `counter`(`doneCount` 역할)를 증가시킵니다. 증가 연산이
(1) 읽기 (2) sleep (3) 쓰기 세 단계로 나뉘어 있어 원자적이지 않습니다.

```cpp
// code/counter_buggy.cpp:14, 19
int local = counter;                                // (1) READ
std::this_thread::sleep_for(std::chrono::milliseconds(5));
counter = local + 1;                                // (2) WRITE
```

## 파일 구성

| 파일 | 역할 |
|---|---|
| `docs/DESIGN.md` | **⓪ 증거 1 (설계 의도)** |
| `docs/ISSUE-42.md` | **⓪ 증거 2 (관찰된 증상)** |
| `code/test_counter.cpp` | **⓪ 증거 3 (요구사항을 인코딩한 테스트)**. `lib_buggy.cpp`/`lib_fixed.cpp` 중 하나와 링크해서 사용 |
| `code/lib_buggy.cpp` / `code/lib_fixed.cpp` | `test_counter.cpp`가 링크할 버그/수정 버전 라이브러리 (로직은 아래 두 실행파일과 동일) |
| `code/counter_buggy.cpp` | **① 원래 버그가 있는 C++ 코드** (트레이스를 눈으로 보는 독립 실행 데모) |
| `Counter.tla` / `Counter.cfg` | **③ counter_buggy.cpp를 보고 만든 모델**. `CounterCorrect`는 ⓪의 증거 3개를 주석으로 인용 |
| `code/counter.cpp` | **⑤ 수정된 C++ 코드**. `std::atomic<int>::fetch_add`로 읽기+쓰기를 원자적 명령 하나로 합침 |
| `CounterFixed.tla` / `CounterFixed.cfg` | **⑤ counter.cpp(수정본)를 보고 만든 모델** |
| `run.sh` | 전체 과정을 순서대로 재현 |

## 실행

```bash
cd tla-example
./run.sh
```

필요한 것: 시스템에 설치된 `g++`(`build-essential`), `java`(`default-jdk`), 그리고
`../tools/tla2tools.jar`(TLA+ 공식 도구, apt 패키지가 아니라 GitHub 릴리스에서 직접 받은 것).

## 실제로 돌려본 결과

### ⓪ 증거 기반 테스트로 요구사항이 실제로 깨지는지 먼저 확인

```
test: 2단계는 정확히 NumWorkers개 완료 후에만 시작되어야 한다
  [FAIL] trial 0: doneCount=1 (expected 3) -- 2단계가 일부 워커 결과 없이 시작될 수 있음 (Issue #42)
  ...
RESULT: 20/20 FAILED
```
`docs/DESIGN.md`가 서술한 요구사항을 `test_counter.cpp`로 그대로 체크했더니, `docs/ISSUE-42.md`가
설명한 증상(워커 결과 누락)과 정확히 일치하는 실패가 100% 재현됩니다.

### ① C++ 코드를 직접 실행해서 버그를 트레이스로 확인

```
--- trial 0 ---
  [pid=1] READ  counter=0
  [pid=2] READ  counter=0
  [pid=3] READ  counter=0
  [pid=1] WRITE counter=1
  [pid=2] WRITE counter=1
  [pid=3] WRITE counter=1
  result: counter=1 (expected=3)  <-- BUG!
...
5 / 5 trials produced a wrong result
```
세 스레드가 전부 `counter=0`을 읽은 뒤에야 쓰기 시작해서, 세 번의 증가 중 두 번이 사라졌습니다.

### ③→④ 증거로부터 도출한 모델을 TLC로 체크 → 결함 발견

```
Error: Invariant CounterCorrect is violated.
State 1: counter=0, pc=<<Read,Read,Read>>
State 2: counter=0, pc=<<Write,Read,Read>>   (P1이 0을 읽음)
State 3: counter=1, pc=<<Done,Read,Read>>    (P1이 0+1=1을 씀)
State 4: counter=1, pc=<<Done,Write,Read>>   (P2가 1을 읽음)
State 5: counter=1, pc=<<Done,Write,Write>>  (P3도 1을 읽음 -- 문제 발생 지점)
State 6: counter=2, pc=<<Done,Done,Write>>   (P2가 1+1=2를 씀)
State 7: counter=2, pc=<<Done,Done,Done>>    (P3도 1+1=2를 씀 -- P2의 증가가 사라짐)
exit code: 12
```

**흥미로운 점**: 실제 C++ 실행에서 관찰된 버그(`counter=1`, 3개 스레드가 전부 겹침)와
TLC가 찾은 반례(`counter=2`, 7단계, P1이 먼저 끝나고 P2·P3만 겹침)가 **서로 다른
인터리빙**입니다. 둘 다 진짜 버그이지만, TLC는 너비 우선 탐색(BFS)으로 **가능한 가장 짧은**
반례부터 보고하기 때문입니다 — Specula 논문 §5.1이 "반례 길이 중앙값 9단계"라고 보고하는
것과 같은 이유입니다. 즉 모델 체커는 우리가 우연히 관찰한 것보다 훨씬 다양한 실패
시나리오를 전수 탐색으로 찾아낼 수 있습니다.

### ⑤→⑥ 수정 후 재검증 — 코드, 모델, 테스트 전부

`counter.fetch_add(1)`로 읽기+쓰기를 원자적 명령 하나로 합쳤습니다.

```
[test_counter + lib_fixed]  RESULT: all 20 trials PASSED
[counter (수정본) 10회]      0 / 10 trials produced a wrong result
[TLC, CounterFixed]         Model checking completed. No error has been found.
                             13 states generated, 8 distinct states found
                             exit code: 0 (전부 정상)
```

## Specula 논문과의 대응관계

| 이 예제 | Specula 논문 |
|---|---|
| `docs/DESIGN.md`, `docs/ISSUE-42.md`, `code/test_counter.cpp` 먼저 작성 | §3.1 "불변조건은 코드가 아니라 문서·이슈·테스트·커밋 등 근거로부터 도출하고, 근거(lineage)를 명시해야 한다" |
| `counter_buggy.cpp` 작성 | 대상 시스템의 실제 소스 코드 (예: ScyllaDB-Raft, Figure 1(a)) |
| 코드를 읽고 `Counter.tla` 작성, 줄 번호로 대응관계 기록 | §3.2.1 레퍼런스 모델 생성 — "모델 변수는 구현 필드에, 액션은 프로그램 지점에 대응" |
| TLC가 `CounterCorrect` 위반 + 반례 발견 | §3.4 모델 체킹으로 불변조건 위반(잠재적 버그) 탐지 |
| BFS 반례(7단계)가 실제 관찰된 버그와 다른 인터리빙 | §5.1 "반례 길이 중앙값 9단계" — 모델 체킹은 사람이 우연히 보는 것보다 넓게 탐색 |
| `fetch_add`로 원자성 확보 + 모델도 `Increment`로 합침 | §3.3.2 "올바른 수정" — 트레이스만 맞추는 임시방편이 아니라 진짜 원자성 반영 |
| C++/테스트/TLA+ 전부 재검증 후 문제없음 확인 | §3.5 자기 진화 루프의 수렴 |
| 이 전체를 사람이 손으로 함 | Specula는 이 과정을 AI 에이전트가 **자동으로, 실제 대규모 코드베이스에 대해** 반복 수행 (48개 시스템, 249개 버그) |

## 참고: 실행 환경

`g++`(build-essential)와 `java`(default-jdk)는 시스템에 정식 설치되어 있습니다.
`tla2tools.jar`(TLA+ 공식 도구, apt 패키지 아님)만 `../tools/`에 따로 받아뒀습니다:

```bash
curl -L -o tools/tla2tools.jar \
  "https://github.com/tlaplus/tlaplus/releases/latest/download/tla2tools.jar"
```

(참고: 이 컨테이너에 처음엔 `g++`/`java`가 전혀 없어서 sudo 없이 로컬 sysroot로 우회했던
적이 있었는데, 이후 `build-essential`/`default-jdk`를 정식 설치하면서 그 우회 코드는
전부 제거했습니다.)
