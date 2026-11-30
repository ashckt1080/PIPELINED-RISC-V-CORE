# 5-Stage Pipelined RISCV CORE | RV32IM + Gshare Branch Predictor

A 32-bit **RV32IM processor** implemented in Verilog with a classic **5-stage in-order pipeline**, a configurable **gshare dynamic branch predictor**, and separate native instruction- and data-memory interfaces.

This project was built primarily to **learn** RISC-V processor architecture by implementing the datapath, control logic, hazards, forwarding, multi-cycle execution, dynamic branch prediction, memory interfaces, and FPGA integration stage by stage.

The processor has passed **48 directed `riscv-tests` ISA tests** with branch prediction both enabled and disabled, as well as five application benchmarks in both configurations. Across the five benchmarks, enabling gshare reduces total execution cycles by **9.21%** and conditional branch mispredictions by **72.64%**. The FPGA implementation has been synthesized, placed, and routed for a **Xilinx Artix-7** device with internal timing met at **100 MHz**.

**Simplified Pipeline Block Diagram**  
*Implementation-specific datapath and control signals are hidden for clarity.*

![Pipeline Block Diagram](architecture.png)

## Pipeline Architecture

The processor follows a classic **5-stage in-order pipeline**: **IF → ID → EX → MEM → WB**, separated by the **IF/ID, ID/EX, EX/MEM, and MEM/WB** pipeline registers.

- **IF (Instruction Fetch):** Computes `PC + 4`, queries the branch predictor, selects the next PC, and issues a fetch through the synchronous instruction-memory interface.
- **ID (Instruction Decode):** Extracts instruction fields, generates immediates, reads the register file, and produces control signals, including source-register usage information for hazard detection.
- **EX (Execute):** Performs ALU operations, forwarding, branch/jump resolution, and iterative RV32M execution. Conditional branches also update the branch predictor.
- **MEM (Memory Access):** Issues and completes load/store requests through the Load/Store Unit (LSU), formats load results, and selects the final writeback value.
- **WB (Writeback):** Writes the selected ALU, RV32M, load, or `PC + 4` result back to the register file.

The instruction-memory output is registered externally to the core and is consumed directly in ID. The **IF/ID register stores the corresponding PC, `PC + 4`, valid bit, and branch-prediction metadata**, rather than registering the instruction word a second time. The instruction-memory enable and IF/ID enable are coordinated so that the instruction and its metadata remain aligned during stalls.

Each pipeline register carries a **valid bit** alongside its data and control signals. A cleared valid bit represents a bubble. Instruction flushing is handled by clearing the valid bits in IF/ID and ID/EX, allowing stale payloads to remain physically present without causing architectural side effects. Valid bits qualify register writes, memory requests, forwarding, predictor updates, and control-flow redirects.

Pipeline registers sample new data only when their **enable** signal is asserted; otherwise, they retain their previous contents. Reset and flush logic can invalidate an entry independently of normal advancement. This allows the pipeline to handle memory backpressure, load-use hazards, branch mispredictions, and multi-cycle execution without requiring every payload field to be cleared when a bubble is inserted.

## Hazard Handling

The processor handles the following pipeline hazards:

- **Data forwarding** from MEM and WB to EX that resolves most RAW dependencies without stalling
- **Load-use stalling** when an instruction depends on load data that is not yet available
- **Branch misprediction and JAL/JALR redirect flushing** to invalidate younger wrong-path instructions
- **Multi-cycle RV32M stalling** while multiply/divide operations occupy the EX stage
- **Data-memory backpressure** that holds pipeline state until a load/store request completes

The processor handles most **RAW data hazards** using a forwarding network in the EX stage. Source register addresses in EX are compared against valid destination register addresses in MEM and WB, with **MEM given priority over WB** when both match. ALU/RV32M results and `PC + 4` can be forwarded directly from MEM, while the final registered writeback value can be forwarded from WB. The forwarded operands are shared by the ALU, RV32M unit, branch comparator, JALR target calculation, and store-data path. Loads are not forwarded from MEM; they use registered WB data instead, keeping the memory-read and load-formatting path out of the EX operand mux.

A **load-use hazard** is detected when a valid load in EX writes a non-zero destination register required by a valid instruction currently in ID. The hazard detector checks whether the decoded instruction actually uses `rs1` or `rs2`, avoiding false dependencies on unused instruction fields. In this case, the PC and IF/ID register are held while a bubble is injected into ID/EX. The load continues through the pipeline, subject to memory readiness, and its result becomes available through WB forwarding. The register file also provides same-cycle WB-to-ID bypassing.

**Control hazards** are resolved in the EX stage. Conditional branches compare their actual direction against the direction speculated in IF. A misprediction redirects the PC to the actual branch target or `PC + 4` and flushes the younger IF/ID and ID/EX entries. Correctly predicted conditional branches do not require a recovery flush. JAL and JALR are resolved in EX and continue to redirect and flush the pipeline independently of the conditional branch predictor.

Data-memory requests can take multiple cycles. The **LSU deasserts `MEM_ready`** while waiting for a request to be accepted and its response to arrive. This holds the in-flight MEM instruction, younger pipeline stages, and MEM/WB state. Once the transaction completes, the result advances into MEM/WB. The `WB_commit` signal prevents a held WB entry from repeatedly writing the register file. EX redirects, predictor training, and the start of new RV32M operations are also gated by memory readiness.

RV32M instructions introduce a separate **multi-cycle EX stall**. The PC, IF/ID, and ID/EX stages are held until the M unit asserts `done`, while older instructions already in MEM and WB can drain whenever memory is ready. EX/MEM receives an invalid entry rather than a valid unfinished M instruction. Once the operation completes, its result advances normally through the pipeline.

## Dynamic Branch Prediction

The processor uses a **gshare branch predictor** in the IF stage, combining global branch history with instruction-address bits to predict conditional branch direction. A Branch Target Buffer (BTB) supplies the corresponding predicted target address.

| Property | Current Implementation |
|---|---|
| Prediction algorithm | Gshare |
| Global History Register (GHR) | 6 bits |
| Pattern History Table (PHT) | 64 entries, each with a 2-bit saturating counter |
| PHT index | `PC[7:2] ^ GHR` |
| PHT storage | Distributed RAM with two asynchronous read ports and one synchronous write port |
| Branch Target Buffer (BTB) | 64-entry direct-mapped table |
| BTB index | `PC[7:2]` |
| BTB tag | `PC[31:8]` (24 bits) |
| BTB target | 32-bit address |
| Prediction stage | IF |
| Resolution and training stage | EX |
| Predicted instructions | Conditional branches |
| Default behavior | Predict not taken on a BTB miss or untrained PHT entry |

The predictor computes the PHT index by XORing six bits of the fetch PC with the six-bit GHR. A taken prediction requires a **valid, tag-matching BTB entry**, a valid PHT entry, and a counter in one of the two taken states. The core only speculates to a predicted target if it is four-byte aligned.

The PHT uses the following two-bit saturating counter states:

| Counter | State | Prediction |
|---|---|---|
| `00` | Strongly not taken | Not taken |
| `01` | Weakly not taken | Not taken |
| `10` | Weakly taken | Taken |
| `11` | Strongly taken | Taken |

On reset, the GHR and both tables' valid bits are cleared. The PHT RAM itself does not require a reset. A previously invalid PHT entry is trained as `01` on its first taken outcome or `00` on its first not-taken outcome. Subsequent outcomes increment or decrement the counter with saturation.

The prediction direction and the original six-bit PHT index are carried through **IF/ID and ID/EX** so that training updates the same counter selected during fetch, even if global history changes before the instruction reaches EX. When a valid conditional branch resolves and MEM is ready, its actual outcome updates the counter and GHR, and its PC tag and computed target update the BTB.

The GHR is updated with **resolved outcomes**, not speculative ones. Branch recovery compares the predicted and actual directions; a separate predicted-target mismatch check is not implemented. JAL and JALR are not predicted by this mechanism.

### Predictor Configuration

Branch prediction can be enabled or disabled using the `BP_ENABLE` parameter in `cpu_top`:

```verilog
cpu_top #(
    .RESET_PC(32'h80000000),
    .BP_ENABLE(1'b1)
) cpu_inst (
    // Connect clock, reset, memory interfaces, and status outputs.
);
```

- `BP_ENABLE = 1'b1`: enables gshare speculation and predictor training.
- `BP_ENABLE = 1'b0`: disables both speculation and training, using sequential `PC + 4` fetching until a taken branch or jump redirects execution in EX.

This parameter allows the same core to be evaluated against a static **predict-not-taken baseline**. The default reset PC is `0x8000_0000`; the FPGA wrapper overrides it to `0x0000_0000`.

## Supported ISA

The core implements the integer computational, control-flow, and memory-access instructions of **RV32I**, together with all eight instructions of the **RV32M** multiplication and division extension.

| ISA | Category | Instructions |
|---|---|---|
| **RV32I** | Integer Arithmetic | `ADD`, `SUB`, `ADDI` |
| | Logical | `AND`, `OR`, `XOR`, `ANDI`, `ORI`, `XORI` |
| | Shifts | `SLL`, `SRL`, `SRA`, `SLLI`, `SRLI`, `SRAI` |
| | Comparisons | `SLT`, `SLTU`, `SLTI`, `SLTIU` |
| | Upper Immediate | `LUI`, `AUIPC` |
| | Branches | `BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU` |
| | Jumps | `JAL`, `JALR` |
| | Loads | `LB`, `LH`, `LW`, `LBU`, `LHU` |
| | Stores | `SB`, `SH`, `SW` |
| **RV32M** | Multiply | `MUL`, `MULH`, `MULHSU`, `MULHU` |
| | Divide | `DIV`, `DIVU` |
| | Remainder | `REM`, `REMU` |

A total of **45 supported instructions** (37 from RV32I and all 8 from RV32M).

`FENCE`, `ECALL`, `EBREAK`, and the `Zifencei` extension (`FENCE.I`) are **not supported**. CSRs, privileged execution, and architectural trap handling are also not implemented. The RV32IM designation describes the implemented instruction subset rather than claiming full architectural compliance.

All eight M-extension instructions are executed using a shared **iterative multi-cycle execution unit** in EX rather than single-cycle combinational multipliers or dividers. The unit uses shift-and-add multiplication and restoring division with 32 iterations for normal operations, plus initialization and result-generation cycles. Division by zero and signed division overflow are handled explicitly.

## Memory System

The core uses separate **instruction and data memory interfaces**. `cpu_top` does not instantiate an instruction ROM, data RAM or Interconnect. The memory implementation is supplied by the surrounding system, making memory capacity and address decoding independent of the CPU core.

The instruction interface is designed for a synchronous instruction memory with a one-cycle read latency and an enable signal. The data interface uses a native **request/response handshake** and supports variable-latency memory transactions through the LSU.

The data path supports byte, halfword, and word accesses with little-endian byte ordering. The LSU uses the lower address bits to select the required byte lanes, generates write strobes, and sign-extends or zero-extends load results.

| Operation | Supported Instructions |
|---|---|
| Byte Load | `LB`, `LBU` |
| Halfword Load | `LH`, `LHU` |
| Word Load | `LW` |
| Byte Store | `SB` |
| Halfword Store | `SH` |
| Word Store | `SW` |

### FPGA Memory Configuration

The supplied [`fpga_top.v`](fpga_top.v) provides a minimal FPGA integration wrapper with separate synchronous instruction ROM and data RAM, both configured for Block RAM inference.

| Property | Instruction Memory | Data Memory |
|---|---|---|
| Organization | 256 × 32-bit words | 256 × 32-bit words |
| Capacity | 1 KiB | 1 KiB |
| Array index | `imem_addr[9:2]` | `dmem_req_addr[9:2]` |
| Access | Synchronous, read-only | Synchronous read/write with byte enables |
| Initialization | Embedded program; unused words initialized to NOP | No explicit initialization |

The FPGA wrapper boots at `0x0000_0000` and initializes its instruction memory directly in Verilog with a ten-instruction demonstration program exercising arithmetic, store/load operations, a conditional branch, and a terminal self-loop. Unused instruction locations are filled with `NOP` (`ADDI x0, x0, 0`). The supplied wrapper does not use `$readmemh` or require a `program.mem` file.

The nominal local memory window is `0x0000_0000`–`0x0000_03FF` for each array. Only address bits `[9:2]` are used, so higher address bits are ignored and addresses outside that window alias into the same memory rather than generating an out-of-range access fault. A larger memory or a different address map can be provided by replacing the wrapper without changing the core's external memory interface.

## Native Memory Interfaces

### Instruction-Memory Interface

| Signal | Direction (CPU) | Description |
|---|---|---|
| `imem_en` | Output | Enables synchronous instruction-memory read |
| `imem_addr[31:0]` | Output | Byte address of the instruction to fetch |
| `imem_rdata[31:0]` | Input | Registered instruction-memory output |

The instruction interface has no independent ready/valid handshake. The external memory must return the instruction using the expected synchronous read timing and hold its output when `imem_en` is deasserted.

### Data-Memory Interface

| Signal | Direction (CPU) | Description |
|---|---|---|
| `dmem_req_valid` | Output | A load/store request is available |
| `dmem_req_ready` | Input | External memory can accept the request |
| `dmem_req_write` | Output | Write when high; read when low |
| `dmem_req_addr[31:0]` | Output | Word-aligned byte address |
| `dmem_req_wdata[31:0]` | Output | Store data shifted into the selected lanes |
| `dmem_req_wstrb[3:0]` | Output | Byte-write enables |
| `dmem_resp_valid` | Input | Response is available |
| `dmem_resp_ready` | Output | LSU is ready to consume the response |
| `dmem_resp_rdata[31:0]` | Input | Read data returned by memory |
| `dmem_resp_err` | Input | Error indication for the response |

- **Request phase:** A transaction is accepted when both `dmem_req_valid` and `dmem_req_ready` are high at a rising clock edge. The LSU records that a request is pending and does not issue another request until the current response is consumed.
- **Response phase:** Both loads and stores require a response. The transaction completes when `dmem_resp_valid` and `dmem_resp_ready` are high. Read data is formatted according to the original load operation; an asserted error indication prevents the faulting instruction from advancing as a valid WB entry.

The external memory can introduce wait states on either phase, and the core holds the in-flight memory operation until completion.

## Functional Verification

Results as of **30/11/2026**.

The processor was evaluated using the RV32I (`ui`) and RV32M (`um`) tests from `riscv-tests`, with branch prediction disabled and enabled. The recorded results are available in [`riscv-tests_result.xlsx`](riscv-tests_result.xlsx).

### ISA Regression Results

| Test Group | BP Disabled | BP Enabled |
|---|---:|---:|
| RV32I (`ui`) | 40/40 PASS | 40/40 PASS |
| RV32M (`um`) | 8/8 PASS | 8/8 PASS |
| **Total executed tests** | **48/48 PASS** | **48/48 PASS** |
| Total cycles | 23,822 | 23,834 |
| Total committed instructions | 13,704 | 13,704 |

These results demonstrate no observed functional discrepancy between the two configurations on the supplied directed ISA suite. They do not establish complete architectural compliance or exhaustive verification.

- `ui/fence_i`: the core does not implement `Zifencei`.
- `ui/ma_data`: the core reports misaligned data accesses rather than transparently completing them.

All 48 executed tests pass in both configurations with identical per-test commit counts. The predictor-enabled run adds only 12 cycles across the suite: `ui/bge` adds four cycles and `ui/bgeu` adds eight cycles, while all other executed tests have identical cycle counts.

## Branch Prediction Benchmark Results

Results as of **30/11/2026**.

To evaluate the performance impact of gshare, five benchmarks were run with `BP_ENABLE` disabled and enabled. All ten benchmark runs completed with **PASS** results, and each benchmark reports the same number of committed instructions and conditional branches in both configurations.

The raw results are available in [`gshare_benchmark.csv`](gshare_benchmark.csv).

### Execution Cycles and CPI

| Benchmark | Commits | BP OFF Cycles | BP ON Cycles | BP OFF CPI | BP ON CPI | Cycle Reduction | Speedup |
|---|---:|---:|---:|---:|---:|---:|---:|
| `median` | 10,514 | 18,303 | 16,381 | 1.741 | 1.558 | 10.50% | 1.117× |
| `qsort` | 226,473 | 394,049 | 350,179 | 1.740 | 1.546 | 11.13% | 1.125× |
| `rsort` | 364,816 | 520,519 | 494,129 | 1.427 | 1.354 | 5.07% | 1.053× |
| `towers` | 7,867 | 14,069 | 13,927 | 1.788 | 1.770 | 1.01% | 1.010× |
| `multiply` | 42,523 | 67,922 | 46,766 | 1.597 | 1.100 | 31.15% | 1.452× |
| **Total** | **652,193** | **1,014,862** | **921,382** | **1.556** | **1.413** | **9.21%** | **1.101×** |

*Cycle reduction = `(cycles_off - cycles_on) / cycles_off × 100`; CPI = `cycles / commits`; speedup = `cycles_off / cycles_on`.*

### Conditional Branch Prediction Accuracy

| Benchmark | Branches | Actual Taken | BP OFF Mispredicts | BP ON Mispredicts | BP OFF Accuracy | BP ON Accuracy |
|---|---:|---:|---:|---:|---:|---:|
| `median` | 3,548 | 1,885 | 1,885 | 924 | 46.87% | 73.96% |
| `qsort` | 60,966 | 37,097 | 37,097 | 15,162 | 39.15% | 75.13% |
| `rsort` | 17,443 | 13,295 | 13,295 | 100 | 23.78% | 99.43% |
| `towers` | 335 | 191 | 191 | 120 | 42.99% | 64.18% |
| `multiply` | 13,150 | 11,881 | 11,881 | 1,303 | 9.65% | 90.09% |
| **Total** | **95,442** | **64,349** | **64,349** | **17,609** | **32.58%** | **81.55%** |

*Direction prediction accuracy = `(branches - mispredicts) / branches × 100`. Totals are calculated from the summed counters rather than averaging per-benchmark percentages.*

### Performance Observations

- Gshare reduces total execution cycles by **93,480**, equivalent to a **9.21% cycle reduction** or **1.101× speedup** at an equal clock frequency.
- Conditional branch mispredictions decrease from **64,349 to 17,609**, a **72.64% reduction**. Aggregate direction prediction accuracy increases from **32.58% to 81.55%**.
- `multiply` shows the largest execution-cycle improvement (**31.15%**), with prediction accuracy rising from 9.65% to 90.09%.
- `rsort` achieves the highest prediction accuracy (**99.43%**), but its overall cycle reduction is 5.07%, illustrating that branch accuracy and total execution time are not directly proportional.
- `towers` shows the smallest cycle reduction (**1.01%**); it has comparatively few conditional branches relative to its committed instruction count.

These results measure the effect of conditional branch prediction on the supplied workloads. They are reported cycle counts, not on-board execution-time measurements. The speedup assumes equal clock frequency for both configurations; separate routed timing and area results for the predictor-disabled design are not supplied.

## FPGA Implementation

Results as of **30/11/2026** (CPU + native BRAM memory wrapper, branch prediction enabled).

The design was synthesized, placed, and routed with **Vivado 2026.1** for the **Xilinx Artix-7 XC7A100T-CSG324-1** device. The routed top-level design is `fpga_top`, with gshare enabled and separate 1 KiB instruction and data memories. The implementation meets the **100 MHz** clock constraint (10 ns period) with no failing internal setup, hold, or pulse-width endpoints.

### Resource Utilization

| Resource | Used | Available | Utilization |
|---|---:|---:|---:|
| Slice LUTs | 2,592 | 63,400 | 4.09% |
| LUTs as Logic | 2,508 | 63,400 | 3.96% |
| LUTs as Distributed RAM | 84 | 19,000 | 0.44% |
| Slice Registers | 1,827 | 126,800 | 1.44% |
| Slices | 1,166 | 15,850 | 7.36% |
| F7 Muxes | 294 | 31,700 | 0.93% |
| F8 Muxes | 136 | 15,850 | 0.86% |
| Block RAM Tiles | 1 | 135 | 0.74% |
| RAMB36/FIFO | 0 | 135 | 0.00% |
| RAMB18 | 2 | 270 | 0.74% |
| DSPs | 0 | 240 | 0.00% |
| BUFGCTRL | 1 | 32 | 3.13% |
| Bonded IOBs | 6 | 210 | 2.86% |

The RV32M multiply/divide unit continues to use FPGA logic and registers rather than dedicated DSP blocks.

The complete FPGA wrapper, including the five-stage pipeline, iterative M unit, gshare predictor, native LSU, and local memories, occupies **4.09% of available Slice LUTs**, **1.44% of Slice Registers**, and **0.74% of Block RAM tiles** on the Artix-7 XC7A100T.

*Utilization figures are from the fully routed design in Vivado 2026.1: [`utilization_routed.rpt`](utilization_routed.rpt).*

### Timing

| Metric | Result |
|---|---:|
| Clock Frequency | **100 MHz** |
| Clock Period | **10.000 ns** |
| Worst Setup Slack (WNS) | **+0.354 ns** |
| Total Negative Setup Slack (TNS) | **0.000 ns** |
| Worst Hold Slack (WHS) | **+0.100 ns** |
| Total Hold Violation (THS) | **0.000 ns** |
| Worst Pulse Width Slack (WPWS) | **+3.750 ns** |
| Total Pulse Width Violation (TPWS) | **0.000 ns** |
| Failing Setup Endpoints | **0** |
| Failing Hold Endpoints | **0** |
| Failing Pulse Width Endpoints | **0** |
| Unconstrained Internal Endpoints | **0** |

The worst setup path runs from the MEM/WB destination-register address to an EX/MEM ALU-result register, with a **9.614 ns** datapath delay. The delay consists of 3.032 ns of logic and 6.582 ns of routing.

The routing report confirms that all **3,727 routable nets** are fully routed, with **zero routing errors**.

*Timing and routing figures are from [`timing_summary_routed.rpt`](timing_summary_routed.rpt) and [`route_status.rpt`](route_status.rpt).*
