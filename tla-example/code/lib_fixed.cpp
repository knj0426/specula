// lib_fixed.cpp
// counter.cpp(수정본)와 동일한 로직(atomic fetch_add)을,
// test_counter.cpp가 링크해서 쓸 수 있는 함수 형태로 제공한다.
#include <atomic>
#include <thread>
#include <vector>

static std::atomic<int> counter{0};

static void increment(int pid) {
    counter.fetch_add(1);
    (void)pid;
}

void reset_and_increment_all(int NumWorkers) {
    counter.store(0);
    std::vector<std::thread> threads;
    for (int i = 1; i <= NumWorkers; ++i) threads.emplace_back(increment, i);
    for (auto &th : threads) th.join();
}

int get_counter() { return counter.load(); }
