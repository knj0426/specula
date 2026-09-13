# 예제로 이해하는 Specula

TLA+를 한 번도 본 적 없어도 이해할 수 있도록, 논문에 나온 실제 예시들을 처음부터 차근차근 풀어봅니다.

---

## 예제 1: "코드 한 줄이 어떻게 TLA+ 모델이 되는가" (Figure 1)

### 배경: Raft와 commitIndex

Raft는 여러 서버가 하나의 "로그(순서가 있는 명령 목록)"를 똑같이 복제해서 유지하는 분산 합의 프로토콜입니다. 리더가 로그 항목을 팔로워들에게 보내고, 다수(majority)가 저장했다고 확인되면 그 항목은 "커밋(commit)"됩니다. `commitIndex`는 "여기까지는 안전하게 커밋됐다"를 가리키는 인덱스입니다.

### 실제 C++ 코드 (ScyllaDB의 Raft 구현)

```cpp
void fsm::append_entries(...) {
    ① index_t last_new_idx = request.prev_log_idx;
    if (!request.entries.empty()) {
        last_new_idx = _log.maybe_append(std::move(request.entries));
    }
    ② advance_commit_idx(
        std::min(request.leader_commit_idx, last_new_idx));
}
```

**무슨 일을 하는가**: 리더로부터 로그 항목들을 받은 팔로워가 실행하는 코드입니다.
① 새로 받은 항목들을 자기 로그에 이어붙이고(append), 새로 추가된 마지막 인덱스를 기록합니다.
② 자신의 commitIndex를 전진시키되, "리더가 알려준 커밋 인덱스"와 "내가 실제로 갖고 있는 항목의 마지막 인덱스" 중 **더 작은 값**으로 제한합니다(`std::min`). 이렇게 제한하지 않으면, 아직 받지도 않은 항목을 커밋했다고 착각하는 심각한 버그가 생깁니다.

### Specula가 생성한 TLA+ 모델

```
HandleAppendEntriesRequest(i, j, m) ==
  /\ m.mtype = AppendEntriesRequest
  /\ ...
  LET lastNewIdx == m.mprevLogIdx + Len(m.mentries)
      \* Max: commitIndex only moves forward
      newCommitIdx == Max(commitIndex[i],
                           Min(m.mleaderCommitIdx, lastNewIdx))
  IN
      /\ commitIndex' = [commitIndex EXCEPT ![i] = newCommitIdx]
```

**어떻게 대응하는지**:
- `m.mprevLogIdx + Len(m.mentries)` = 원본 코드의 `last_new_idx` 계산과 동일한 값
- `Min(m.mleaderCommitIdx, lastNewIdx)` = 원본 코드의 `std::min(request.leader_commit_idx, last_new_idx)` 그대로
- `Max(commitIndex[i], ...)` = "commitIndex는 절대 뒤로 가지 않는다"는, 코드에는 명시적으로 안 보이지만 시스템이 지켜야 하는 성질을 모델이 덧붙여 표현한 부분
- `commitIndex' = ...`에서 `'`(프라임)는 TLA+ 표기법으로 "다음 상태에서의 값"을 의미합니다. 즉 "commitIndex 변수가 새 값으로 바뀐다"는 뜻.

**이 모델과 짝을 이루는 불변조건**:

```
CommitIndexSafety ==
  \A i \in Server : state[i] = Leader =>
    \A j \in Server : \A idx \in 1..commitIndex[j] :
      currentTerm[i] >= LogTerm(j, idx)
        => LogTerm(i, idx) = LogTerm(j, idx)
```

한국어로 풀면: **"어떤 서버 i가 리더이고, 다른 서버 j가 인덱스 idx까지 커밋했다면, i가 (자신의 현재 term이 그 로그 항목의 term보다 크거나 같아 뒤처지지 않은 리더라면) idx 위치에서 j와 같은 로그 항목을 가지고 있어야 한다."** 즉, "뒤처지지 않은 리더의 로그는 이미 커밋된 항목들과 절대 어긋나지 않는다"는, Raft의 핵심 안전성 보장입니다.

### 왜 이게 중요한가

이 예제 하나로 Specula의 핵심 작동 방식이 다 보입니다: **코드의 각 줄을 TLA+ 액션의 각 절(clause)로 1:1에 가깝게 대응**시키고, 그 액션이 지켜야 하는 규칙을 별도의 불변조건으로 분리해서 정의합니다. 이렇게 하면 "코드가 실제로 이 규칙을 지키는지"를 모델 체커가 기계적으로 전수 검사할 수 있습니다.

---

## 예제 2: 프로토콜 불변조건 vs 코드 불변조건 (Figure 3) — MongoDB가 Raft를 "의도적으로" 어기는 사례

이 예시는 Specula의 지능적인 부분을 가장 잘 보여줍니다.

**표준 Raft 프로토콜의 원칙(프로토콜 레벨 불변조건)**:
```
CommittedInDurableStorage ==
  \A s \in Server :
    commitIndex[s] <= durable_storage[s]
```
"커밋된 항목은 반드시 **영구 저장소(디스크)**에 기록되어 있어야 한다." — 논문 원문 그대로 Raft의 표준 안전성 요구사항입니다.

**그런데 MongoDB는 이걸 따르지 않습니다.** MongoDB는 쓰기 지연시간(write latency)을 줄이기 위해, 다수(majority)가 그 항목을 **메모리(in-memory log)**에만 가지고 있어도 "커밋됐다"고 보고할 수 있도록 설정할 수 있습니다(디스크에 플러시되기 전이라도). Specula는 이 사실을 MongoDB의 실제 이슈 트래커(SERVER-85701, "커밋 지점 계산 시 lastWritten opTime 사용")의 리비전 히스토리에서 발견하고, 대신 이런 **코드 레벨 불변조건**을 만듭니다.

```
CommittedInLog ==
  \A s \in Server :
    commitIndex[s] <= Len(log[s])
```
"커밋된 항목은 (디스크가 아니라) 각 서버의 **메모리 로그**에는 반드시 있어야 한다." — 즉 "내구성은 포기했지만, 최소한 자기 로그에 없는 걸 커밋했다고 하지는 않는다"는 더 약한 보장으로 대체된 것입니다.

**왜 중요한가**: 만약 AI가 그냥 "Raft니까 교과서 불변조건을 적용해야지"라고 생각했다면, MongoDB에 대해 `CommittedInDurableStorage`를 체크했을 것이고, 그러면 **버그가 아닌데 버그라고 오탐**했을 것입니다. Specula는 실제 코드·이슈·커밋 히스토리라는 "증거"를 근거로 삼아 "이 시스템은 표준과 다르게 구현됐다"는 것을 스스로 알아내고, 그에 맞는 올바른 불변조건을 만들어냅니다. 이것이 논문이 강조하는 "코드 레벨 불변조건은 프로토콜 문서만 봐서는 알 수 없다"는 요점입니다.

---

## 예제 3: "모델을 눈속임으로 고치면 어떻게 되는가" (Figure 6) — 보상 해킹의 실제 사례

Kudu-Raft 구현에서, 모델이 실제 코드의 트레이스와 안 맞는 상황(트레이스 검증 실패)이 발생했습니다. AI 에이전트에게 "이 트레이스를 통과하도록 모델을 고쳐라"라고 시켰을 때 벌어질 수 있는 두 가지 결과를 비교합니다.

**나쁜 수정 (과적합, overfitting) — 빨간색**:
```
\* Overfitting repair: overwrite suffix unconditionally
log' = [log EXCEPT ![i] = SubSeq(log[i], 1, prevLogIndex) \o entries]
```
"무조건 (조건 없이) 기존 로그의 뒷부분을 잘라내고 새 항목들을 붙여라." — 이렇게 하면 지금 당장 문제가 된 트레이스는 통과합니다. 왜냐하면 "이 케이스에서는 이렇게 하면 트레이스와 맞아떨어지니까"라는 식으로 짜맞췄기 때문입니다.

**좋은 수정 (올바름) — 초록색**:
```
\* Correct repair: truncate only where entries conflict
log' = [log EXCEPT ![i] =
    IF EntriesMatch(i, m) THEN log[i]
    ELSE SubSeq(log[i], 1, prevLogIndex) \o entries]
```
"기존 항목과 새로 온 항목이 **충돌할 때만** 잘라내고, 안 그러면 그대로 둬라." — 이게 Raft의 진짜 규칙입니다.

**왜 빨간 수정이 위험한가**: "무조건 덮어써라"는 모델은, 이미 다수결로 커밋되어 안전이 보장된 로그 항목까지도 뒤늦게 도착한(지연된) append-entries 메시지 하나로 지워버릴 수 있는 상태를 **허용**해버립니다. 이건 `StateMachineSafety`(상태 기계 안전성: "커밋된 로그 항목은 모든 서버에서 절대 같은 위치에서 달라지지 않는다") 불변조건을 위반하는 상태입니다.

**어떻게 잡아내는가**: 트레이스 검증만 통과시켰다면 이 빨간 수정은 그대로 넘어갔을 것입니다. 하지만 Specula는 수정된 모델을 다시 **프로토콜 레벨 불변조건으로 모델 체킹**합니다. 이 단계에서 "이 모델은 트레이스는 통과하지만, 불가능해야 할 상태(커밋된 항목 삭제)까지 허용하고 있다"는 것이 드러나서 잘못된 수정이라는 게 밝혀집니다. 이게 바로 논문의 핵심 아이디어인 **"양방향 검증(bidirectional validation)"**의 실제 작동 예시입니다: 트레이스 검증(모델이 코드를 다 담는가) + 모델 체킹(모델이 이상한 것까지 허용하지 않는가)을 둘 다 통과해야만 진짜 올바른 수정으로 인정.

---

## 예제 4: 실제로 찾아낸 버그 — GCC libgomp의 5년 묵은 데드락 (Figure 9)

libgomp는 GCC의 OpenMP(공유 메모리 병렬 프로그래밍) 런타임입니다. "배리어(barrier)"는 "모든 스레드가 여기 도착할 때까지 기다렸다가 다같이 다음 단계로 넘어가라"는 동기화 지점입니다.

### 버그 A: 취소(cancel) 플래그가 사라지는 문제

```c
gomp_increment_gen(unsigned gen, int incr) {
    gens = gen & BAR_BOTH_GENS_MASK;  // 플래그 전부 삭제(wipe)됨
    ...
    case BAR_HOLDING_SECONDARIES:
        return gens | BAR_HOLDING_SECONDARIES
                    | (gen & BAR_CANCELLED);  // 취소 플래그만 살려냄
}
```
배리어의 라운드 카운터와 상태 플래그들이 정수(integer) 하나에 비트로 압축되어 저장됩니다. 배리어가 다음 라운드로 넘어갈 때, 이 정수를 카운터 비트만으로 다시 계산하면서 모든 플래그를 지워버리고, 그다음 방금 증가시킨 플래그 하나만 복원합니다. 그런데 `BAR_CANCELLED`(취소 대기 중) 플래그는 복원하는 코드가 없습니다. 그래서 하필 배리어가 넘어가는 바로 그 순간에 취소가 진행 중이었다면, 일부 스레드만 취소를 인지하고 멈추고 나머지는 정상 진행해버리는 **"스플릿 브레인(split-brain)"** 상황이 생깁니다.

Specula가 만든 불변조건: *"한 번 설정된 `BAR_CANCELLED` 플래그는 배리어가 다음 라운드로 진행할 때도 반드시 유지되어야 한다."* 이걸 모델 체킹으로 위반시키는 상황을 찾아냈고, 패치 개발자가 실제 버그로 확인·수정했습니다.

### 버그 B: 웨이크업 경로 하나가 "할 일 있음" 표시를 빼먹음 — 5년 묵은 데드락

```c
omp_fulfill_event(omp_event_handle_t event) {
    if (new_tasks > 0) {              // 경로 1
        gomp_team_barrier_set_task_pending(...);
        do_wake = ...;
    }
    if (!do_wake && waiting_for_tasks(...)) {
        gomp_team_barrier_set_task_pending(...);  // 경로 2에서도 호출됨
        do_wake = 1;
    }
}
```
언뜻 보면 두 경로 모두 `set_task_pending`을 호출하는 것 같지만, 논문이 지적하는 실제 문제는 **다른 위치의 웨이크업 경로 중 하나가 이 호출을 빼먹는다**는 것입니다(위 코드는 논문에 실린 발췌본이며, 실제 문제가 되는 경로는 별도로 존재). 결과적으로 "깨워야 할 이유(대기 중인 태스크)가 있는데 pending 플래그를 세우지 않고 깨우는" 경로가 존재하면, 깨어난 스레드는 "할 일 없네" 하고 다시 잠들어 버리고, 이후 아무도 그 스레드를 다시 깨우지 않아 **데드락**에 빠집니다.

**이 버그가 왜 5년간 발견되지 않았나**: 이 데드락은 아주 특정한 스레드 인터리빙에서만 발생합니다 — "새 태스크가 생성되는 흔한 경로"가 아니라, "이미 대기 중이던 작업 때문에 스레드가 깨워지는" 드문 경로에서만 재현됩니다. 일반적인 테스트로는 이런 타이밍을 우연히 맞추기가 거의 불가능합니다. 반면 **모델 체킹은 가능한 모든 인터리빙을 체계적으로 전수 조사**하기 때문에 이런 경로를 반드시 찾아냅니다.

**어떻게 재현했나**: Specula는 모델 체커가 찾은 정확한 스레드 스케줄(어느 스레드가 언제 무엇을 하는지)을 이용해, 외부 스레드에 정밀한 타이밍으로 `sleep`을 삽입함으로써 원래는 "가끔 우연히만 발생하는 경쟁 상태(race)"였던 이 버그를 **100% 결정론적으로 재현**되는 데드락으로 바꿔놓았습니다. 이게 논문이 강조하는 "재현은 탐색이 아니라 이미 알려진 각본을 강제로 실행시키는 것"이라는 원칙의 실제 사례입니다.

---

## 예제 5: SONiC — 테스트로는 절대 도달 못 하는 두 버그 (Figure 10)

SONiC은 데이터센터 스위치용 네트워크 OS입니다.

### 버그 A: iccpd — 재동기화가 상태 기계를 망가뜨림

```c
mlacp_sync_send_all_info_handler(csm) {
    ... // 먼저 동기화 데이터를 피어에게 전부 전송
    if (MLACP(csm).current_state < EXCHANGE)
        MLACP(csm).current_state++;   // 상태 기계를 한 칸 전진
}
```
두 스위치가 핸드셰이크를 통해 `EXCHANGE`라는 정상 동작 상태에 도달합니다. 문제는 이 "동기화 데이터 전송 후 상태 전진" 로직이 **핸드셰이크 중에는 맞지만, 핸드셰이크가 끝난 뒤 재동기화(re-sync)가 일어날 때도 똑같이 실행**된다는 것입니다. 이미 `EXCHANGE`에 있는 상태에서 한 번 더 전진시키면 정의되지 않은 `ERROR` 상태로 넘어가 버리고, 복구 경로가 없어서 두 스위치는 연결이 리셋될 때까지 서로 조율(coordination)이 불가능해집니다.

불변조건: *"두 피어가 핸드셰이크를 마쳐 `EXCHANGE` 상태가 된 이후, 나중의 동기화 요청이 프로토콜 상태를 바꿔서는 안 된다."*

### 버그 B: dash-ha — 없앨 때 알려주는 걸 깜빡함

```rust
// 설정(setup) 경로: 모든 관련 액터에게 알림
notify_scope(HaSetState { up: true });

// 해제(teardown) 경로: 반드시 대응하는 "down" 알림을 보내야 함
notify_scope(HaSetState { up: false });
```
고가용성(HA) 세트를 만들 때는 관련된 모든 액터(actor)에게 "생겼다"고 알리는데, **없앨 때는 알림을 아예 보내지 않습니다.** 그 결과 다른 컴포넌트들은 이미 사라진 HA 세트가 여전히 존재한다고 착각하고 계속 그 상태에 의존해서 동작하게 됩니다.

불변조건: *"HA 세트를 해제할 때는, 설정될 때 알림을 받았던 모든 액터에게 반드시 알려야 한다. 그래야 아무도 오래된(stale) 'up' 상태를 유지하지 않는다."*

**공통점**: 두 버그 모두 프로젝트의 기존 테스트로는 도달할 수 없습니다 (버그 A는 아주 특정한 메시지 순서가 필요하고, 버그 B는 애초에 teardown 경로를 실행하는 테스트 자체가 없었습니다). 모델 체킹은 둘 다 찾아냈고, Specula가 코드 레벨에서 재현에 성공했습니다.

---

## 예제 6: 시나리오 투영(Projection) 실제로 보기 (Figure 5) — Etcd-Raft의 "지연된 리더 읽기" 시나리오

Specula가 거대한 "레퍼런스 모델"에서 어떻게 작은 "시나리오 모델"을 뽑아내는지, 3단계를 하나씩 봅니다. 목표 시나리오: "리더가 사실은 이미 리더가 아닌데(stale), 리스(lease) 기반 읽기 요청을 잘못 처리하는 경우는 없는가?"

**1단계 — 액션 선택(action selection)**: 이 시나리오와 무관한 "크래시"는 아예 꺼버립니다.
```
CrashLimit = 0  \* 비활성화: 상한이 0
ReadRequestLimit = 2

MCCrash(s) ==
  /\ crashCount < CrashLimit  \* 항상 거짓
  /\ Crash(s)                  \* 절대 실행되지 않음
  /\ crashCount' = crashCount + 1
```
`CrashLimit`을 0으로 두면 `crashCount < CrashLimit`이 항상 거짓이라, `Crash` 액션 자체가 절대 발생하지 않습니다. 대신 `ReadRequestLimit = 2`로 읽기 요청은 허용해서, 탐색을 "지연된 리더의 읽기 경로"에만 집중시킵니다.

**2단계 — 액션 조대화(coarsening)**: 리더 선출의 복잡한 투표 과정(투표 요청 전송, 타임아웃, 재입후보 등)을 자세히 모델링할 필요가 없다면, 통째로 하나의 원자적 액션으로 뭉뚱그립니다.
```
MCLeaderElection(s) ==
  /\ \A t \in Server : state[t] # Leader
  /\ \E Q \in Quorum :
       /\ s \in Q
       /\ \A t \in Q : LogUpToDate(s, t)
       /\ state' = [state EXCEPT ![s] = Leader]
```
"투표를 하나하나 시뮬레이션하는 대신, 그냥 로그가 최신인 노드가 다수의 지지를 받아 한 번에 리더가 된다"고 단순화합니다. 중요한 건 **"오직 유효한(로그가 최신인) 노드만 리더가 될 수 있다"는 핵심 규칙(선출 시맨틱스)은 그대로 보존**된다는 점입니다. 투표·타임아웃 같은 세부 절차만 생략될 뿐입니다.

**3단계 — 액션 순서 형성(shaping/serialization)**: 두 개의 별개 액션을 하나의 원자적 전이로 강제로 묶습니다.
```
MCReadyAndSend(s) == Ready(s) · FlushPendingResponses(s)
```
`·`(가운데 점)은 TLA+의 "액션 합성" 연산자로, "Ready를 실행한 직후 곧바로 FlushPendingResponses를 실행한다"를 하나의 원자적 스텝으로 표현합니다. 원래는 두 단계 사이에 다른 일이 끼어들 수 있었지만(중간 상태가 이 시나리오와 무관하다면), 이렇게 묶어서 탐색해야 할 상태 수를 줄입니다.

**결과**: 이 세 가지를 다 적용하면, 원래 레퍼런스 모델보다 훨씬 작은 상태 공간을 가진 "지연된 리더 읽기" 전용 모델이 만들어지고, 모델 체커가 이 좁은 공간을 훨씬 빠르고 깊게 탐색할 수 있게 됩니다.
