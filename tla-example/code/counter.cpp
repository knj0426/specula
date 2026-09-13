// counter.cpp
//
// 여러 스레드가 공유 카운터 하나를 증가시킨다.
// [수정] 읽기+쓰기를 std::atomic::fetch_add 하나의 원자적 연산으로 합쳐서,
// 그 사이에 다른 스레드가 끼어들 수 없게 했다 (TLC가 찾은 결함에 대한 수정).
#include <atomic>
#include <cstdio>
#include <cstdlib>
#include <thread>
#include <vector>

static std::atomic<int> counter{0}; // 여러 스레드가 공유하는 상태

static void increment(int pid) {
    int result = counter.fetch_add(1) + 1;                 // READ+WRITE가 원자적
    std::printf("  [pid=%d] INCR  counter=%d\n", pid, result);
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

        int result = counter.load();
        std::printf("  result: counter=%d (expected=%d)%s\n", result, N,
                     result != N ? "  <-- BUG!" : "");
        if (result != N) ++bugs;
    }

    std::printf("\n%d / %d trials produced a wrong result\n", bugs, trials);
    return bugs > 0 ? 1 : 0;
}
