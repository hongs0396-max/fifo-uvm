# Synchronous FIFO: UVM 검증 환경

[English](README.md)

8비트 × 4워드 동기식 FIFO를 위한 UVM 검증 환경입니다. 기준 모델이 DUT의
`full` / `empty` 출력에 의존하던 기존 Verilog 테스트벤치를 대체합니다.

**개인 작업** · SystemVerilog, UVM-1.2, Synopsys VCS W-2024.09-SP1 · 2026.09

## 기존 테스트벤치의 문제

FIFO는 처음에 Verilog 테스트벤치로 검증했습니다(랜덤 256회, 실제 pop 113회, 순서
불일치 0건). 그런데 기준 모델이 DUT가 허용할 때만 저장·비교했습니다.

```verilog
if (!full & push) compare_buffer[push_cnt] = wdata;
if (!empty & pop) if (compare_buffer[pop_cnt] == rdata) ...
```

기준 모델이 DUT의 `full` / `empty`를 자기 조건으로 쓰기 때문에, 플래그가 틀려도
모델이 그 오류를 그대로 따라 해서 PASS가 됩니다. 예를 들어 `full`이 한 칸 일찍
올라가면 모델도 저장을 건너뛰어서 데이터 순서는 여전히 맞습니다. 실제로 검증된
것은 데이터 순서뿐이었고, 플래그는 검증되지 않았습니다.

## 검증 환경 구조

```
fifo_test
└─ fifo_environment
   ├─ fifo_agent
   │  ├─ sequencer
   │  ├─ driver   ── negedge에 push / pop / wdata 인가
   │  └─ monitor  ── clocking block(#1step)으로 샘플링 ─┐ analysis_port
   ├─ fifo_scoreboard  ◀───────────────────────────────┤
   └─ fifo_coverage    ◀───────────────────────────────┘
```

- **Scoreboard 기준 모델:** 독립 큐 `ref_q`. 기대 플래그는 큐 크기로 계산합니다
  (`exp_empty = size == 0`, `exp_full = size == DEPTH`). 판정과 큐 갱신 어디에도 DUT
  출력을 조건으로 쓰지 않습니다.
- **매 트랜잭션 검사:** `full`, `empty`, 그리고 유효한 pop일 때 `rdata`와 큐 맨 앞 값 비교
- **모니터 샘플링:** `rdata`는 `mem[rptr]` 조합 읽기이고 `rptr`은 클럭 엣지에 바뀝니다.
  `#1step`(preponed) 샘플링으로 다음 값이 아니라 실제로 pop된 값을 잡습니다.
- **시퀀스:** `fifo_fill_seq`(push 8회, overflow), `fifo_drain_seq`(pop 8회, underflow),
  `fifo_rand_seq`(push / pop / 데이터 무작위 300회)
- **커버리지:** `{push, pop}` 조합, full 상태에서 push, empty 상태에서 pop, push / pop
  조합 × `full`, push / pop 조합 × `empty`

## 결과

![VCS 실행 로그](img/vcs_result_log.png)

| | 수 |
|---|---|
| Pass / fail | **829 / 0** |
| 플래그 검사 (`full` + `empty`) | 632 = 샘플 316 × 2 (reset 검사 1 + 트랜잭션 315) |
| 데이터 검사 (`rdata`) | 197 = drain 4 + random 193 |
| Functional coverage | 출력한 4개 항목 모두 100 % |

로그에서 가드 동작도 확인했습니다. depth 4에 push를 8회 넣었을 때 4개만 저장되고
(쓰기 포인터 정지, `full` 유지), 이어진 pop 8회에서는 그 4개만 나왔습니다.

| 항목 | 기존 Verilog TB | UVM |
|---|---|---|
| 데이터 순서 / wrap-around | 검증 | 검증 |
| `full` / `empty` 정확성 | 미검증 (자기참조) | 검증 (632건) |
| overflow / underflow 시 포인터 동작 | 미검증 | 검증 |
| 충분성 측정 | 없음 | Functional coverage |

## 파일

```
rtl/fifo.v            FIFO (register_file + control_unit), WIDTH = 2 → depth 4
tb/tb_fifo_uvm.sv     interface, sequence, agent, scoreboard, coverage, test, top
```

## 실행

Synopsys VCS 예시:

```bash
vcs -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps -kdb -debug_access+all \
    rtl/fifo.v tb/tb_fifo_uvm.sv
./simv +UVM_TESTNAME=fifo_test
```

`$fsdbDumpfile` / `$fsdbDumpvars`는 Verdi가 있어야 동작합니다. 없으면 두 줄을 지우고 실행하세요.

## 한계와 다음 단계

- **full일 때 push와 pop 동시 요청:** RTL은 push를 버리고 pop만 수행합니다. 흔한
  방식(pop과 push 동시 수행)과 다르고, 이를 정한 스펙 문서가 없습니다. 다음 단계는
  동작을 스펙으로 확정하고 SVA로 고정하는 것입니다.
- **커버리지가 아직 DUT 플래그를 샘플링:** `cp_full` / `cp_empty`가 DUT 출력을 쓰고
  bin 수도 적어서 첫 실행에 100 %가 나왔습니다. 다음 단계는 scoreboard의 기대 플래그를
  샘플링하고 점유량·전이 bin을 추가하는 것입니다.
- **Scoreboard의 `DEPTH`가 상수:** `WIDTH`를 바꾸면 기대값이 틀립니다. 다음 단계는
  `uvm_config_db`로 전달하고 WIDTH 2 / 3 / 4 회귀를 돌리는 것입니다.
- **리셋과 재현성:** 초기 리셋만 검증했고, 랜덤 시드를 기록하지 않았습니다.
