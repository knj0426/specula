// lib_buggy.cpp
// counter_buggy.cpp와 동일한 로직(락 없는 read-sleep-write)을,
// test_counter.cpp가 링크해서 쓸 수 있는 함수 형태로 제공한다.
#include <chrono>
#include <thread>
#include <vector>

static int counter = 0;

static void increment(int pid) {
    int local = counter;                                        // (1) READ
    std::this_thread::sleep_for(std::chrono::milliseconds(5));
    counter = local + 1;                                        // (2) WRITE
    (void)pid;
}

void reset_and_increment_all(int NumWorkers) {
    counter = 0;
    std::vector<std::thread> threads;
    for (int i = 1; i <= NumWorkers; ++i) threads.emplace_back(increment, i);
    for (auto &th : threads) th.join();
}

int get_counter() { return counter; }
