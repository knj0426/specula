# Specula 논문 완전 분석 패키지

**원문**: Cheng, Q., Pial, S.M.R., Tang, R., Su, Y., Ma, E., Hackett, F., Beschastnikh, I., Huang, Y., Xu, T. (2026).
*Specula: Scaling formal specifications for autonomous model checking of system code.*
arXiv:2607.25333v2 [cs.SE], 2026년 8월 3일. (CC BY 4.0)
원문 링크: https://arxiv.org/abs/2607.25333

이 폴더는 위 논문을 100% 이해하기 위해 만든 자료 모음입니다. 아래 순서대로 읽는 것을 권장합니다.

## 읽는 순서

1. **[02_summary_ko.md](02_summary_ko.md)** — 5분 요약본. 이 논문이 뭘 하는지, 왜 중요한지 빠르게 파악.
2. **[03_glossary_ko.md](03_glossary_ko.md)** — 용어 해설집. 본문을 읽기 전에 훑어보면 이해가 훨씬 쉬워집니다.
3. **[01_detailed_walkthrough_ko.md](01_detailed_walkthrough_ko.md)** — 논문 전 섹션을 한국어로 상세히 재구성한 해설(완역 수준의 상세 설명). 원문 구조(1~8장)를 그대로 따라갑니다.
4. **[05_examples_ko.md](05_examples_ko.md)** — 논문에 나온 실제 코드/버그 예시를 하나씩 뜯어보는 문서. TLA+를 몰라도 이해되도록 처음부터 설명합니다.
5. **[04_analysis_report_ko.md](04_analysis_report_ko.md)** — 비판적 분석 리포트: 강점, 한계, 관련 연구 대비 위치, 실무 시사점.
6. **HTML 발표자료** — Artifact로 게시된 슬라이드 (링크는 대화 마지막에 별도 전달).

## 한 줄 요약

Specula는 Claude Code 같은 AI 코딩 에이전트를 시켜서, MongoDB·etcd·GCC 같은 실제 대규모 시스템 코드로부터 **TLA+ 정형 명세(모델 + 불변조건)를 자동으로 만들고**, 그 명세로 **모델 체킹을 돌려 버그를 찾고**, 찾은 버그를 **실제 코드에서 재현 가능한 테스트로 변환**해주는 완전 자동화 시스템입니다. 48개 오픈소스 시스템에 적용해 249개의 버그(그중 상당수는 기존 테스트로는 절대 못 찾는 깊은 동시성/분산 버그)를 찾아냈습니다.
