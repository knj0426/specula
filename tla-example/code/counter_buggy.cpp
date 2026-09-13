// counter_buggy.cpp
//
// counter.cpp의 "수정 전" 버전을 그대로 보존해둔 파일 (기록/비교용).
// 여러 스레드가 공유 카운터 하나를 증가시킨다. 락(lock)이 없다.
// "증가"는 (1) 읽기 (2) 쓰기, 두 단계로 나뉘어 있다.
//
// ../Counter.tla 는 바로 이 파일을 보고 만든 모델이다.
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <vector>

static int counter = 0; // 여러 스레드가 공유하는 상태

static void increment(int pid) {
    int local = counter;                                   // (1) READ  (line 14)
    std::printf("  [pid=%d] READ  counter=%d\n", pid, local);

    std::this_thread::sleep_for(std::chrono::milliseconds(5)); // 두 단계 사이 여유

    counter = local + 1;                                   // (2) WRITE (line 19)
    std::printf("  [pid=%d] WRITE counter=%d\n", pid, counter);
}

int main(int argc, char **argv) {
    const int N = 3;
    int trials = argc > 1 ? std::atoi(argv[1]) : 5;

    int bugs = 0;
    for (int t = 0; t < trials; ++t) {
        counter = 0;
        std::printf("--- trial %d ---\n", t);

        std::vector<std::thread> threads;
        for (int i = 1; i <= N; ++i) threads.emplace_back(increment, i);
        for (auto &th : threads) th.join();

        std::printf("  result: counter=%d (expected=%d)%s\n", counter, N,
                     counter != N ? "  <-- BUG!" : "");
        if (counter != N) ++bugs;
    }

    std::printf("\n%d / %d trials produced a wrong result\n", bugs, trials);
    return bugs > 0 ? 1 : 0;
}
