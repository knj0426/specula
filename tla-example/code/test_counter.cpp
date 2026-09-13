// test_counter.cpp
//
// docs/DESIGN.md 의 요구사항("2단계는 정확히 NumWorkers개의 워커가 전부 완료를
// 보고한 뒤에만 시작되어야 한다")을 코드로 인코딩한 테스트.
//
// increment_impl.h 를 통해 counter.cpp(버그 버전) 또는 counter_fixed.cpp(수정
// 버전) 중 하나를 골라 링크해서 테스트한다.
#include <cassert>
#include <cstdio>
#include <thread>
#include <vector>

// counter.cpp 또는 counter의 fixed 버전이 아래 두 심볼을 제공해야 한다.
extern void reset_and_increment_all(int NumWorkers);
extern int get_counter();

int main() {
    const int NumWorkers = 3;
    const int TRIALS = 20;

    printf("test: 2단계는 정확히 NumWorkers개 완료 후에만 시작되어야 한다\n");
    int failures = 0;
    for (int t = 0; t < TRIALS; ++t) {
        reset_and_increment_all(NumWorkers);
        int doneCount = get_counter();
        if (doneCount != NumWorkers) {
            printf("  [FAIL] trial %d: doneCount=%d (expected %d) "
                   "-- 2단계가 일부 워커 결과 없이 시작될 수 있음 (Issue #42)\n",
                   t, doneCount, NumWorkers);
            ++failures;
        }
    }

    if (failures > 0) {
        printf("RESULT: %d/%d FAILED\n", failures, TRIALS);
        return 1;
    }
    printf("RESULT: all %d trials PASSED\n", TRIALS);
    return 0;
}
