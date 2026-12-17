# RISC-V CPU Simulator

A cycle-level simulator for a 64-bit RISC-V CPU, written in C++11. It loads RISC-V ELF programs compiled with GCC and runs them on a model of the classic 5-stage pipeline, with data forwarding, hazard stalls, branch prediction and a 3-level cache hierarchy.

![Simulator architecture](doc/arch.png)

## Features

- **54 instructions**: the RV64I base integer set (loads and stores, ALU operations, branches, jumps, the 32-bit `*W` variants and `ecall`) plus `MUL`, `MULH`, `DIV` and `REM`.
- **5-stage pipeline** (fetch, decode, execute, memory, write-back), simulated cycle by cycle:
  - data forwarding from the execute, memory and write-back stages
  - stalls for load-use hazards
  - pipeline flushes when a branch is mispredicted
- **4 branch prediction strategies**: always taken, always not taken, backward-taken/forward-not-taken, and a 2-bit saturating-counter predictor.
- **3-level cache hierarchy** (32 KB / 256 KB / 8 MB, 8-way set associative) with LRU replacement, write-back and write-allocate.
- **Debugging tools**: a per-cycle trace of the pipeline and registers, single-step mode, and a dump of the execution history and memory.

## Build

Requires CMake 3.10 or newer and a C++11 compiler.

```
mkdir build
cd build
cmake ..
make
```

Without CMake, compile directly from the project root:

```
g++ -std=c++11 -O2 -Iinclude src/*.cpp -o Simulator
```

## Usage

```
./Simulator <riscv-elf-file> [-v] [-s] [-d] [-b strategy]
```

| Flag          | Meaning                                                                                  |
| ------------- | ---------------------------------------------------------------------------------------- |
| `-v`          | Verbose: print the pipeline and register state every cycle (redirect to a file to analyze) |
| `-s`          | Single step: press Enter to advance one cycle, or type `d` to dump memory to `dump.txt`  |
| `-d`          | Write the execution history and a memory dump to `dump.txt` when the program exits       |
| `-b strategy` | Branch prediction strategy: `AT`, `NT` (default), `BTFNT` or `BPB`                       |

Example:

```
$ ./Simulator riscv-elf/ackermann.riscv -b BPB
Ackermann(0,0) = 1
Ackermann(0,1) = 2
...
Ackermann(3,4) = 125
Program exit from an exit() system call
------------ STATISTICS -----------
Number of Instructions: 431337
Number of Cycles: 564435
Avg Cycles per Instruction: 1.3086
Branch Prediction Accuracy: 0.9595 (Strategy: Branch Prediction Buffer)
Number of Control Hazards: 35528
Number of Data Hazards: 279601
Number of Memory Hazards: 47773
-----------------------------------
--------- CACHE STATISTICS --------
L1: 2991688 reads, 439820 writes, 3431357 hits, 151 misses (miss rate 0.00%)
L2: 9664 reads, 0 writes, 9513 hits, 151 misses (miss rate 1.56%)
L3: 9664 reads, 0 writes, 9513 hits, 151 misses (miss rate 1.56%)
-----------------------------------
```

## How it works

### Pipeline

Every cycle, `Simulator::simulate()` runs the five stages: `fetch()`, `decode()`, `execute()`, `memoryAccess()` and `writeBack()`. Each stage reads the pipeline register written in the previous cycle (`fReg`, `dReg`, `eReg`, `mReg`) and writes a new one (`fRegNew`, `dRegNew`, ...). At the end of the cycle the new registers replace the old ones, which reproduces the effect of hardware stages running in parallel.

Hazards are handled as follows:

- **Data hazards.** Results are forwarded to the operands of the instruction in decode from the execute, memory and write-back stages. When several stages forward the same register, the youngest value wins. Values destined for the `zero` register are never forwarded.
- **Load-use hazards.** If the instruction in decode needs a value that is still being loaded, fetch and decode stall for one cycle and a bubble enters execute.
- **Control hazards.** Branches are predicted in decode and resolved in execute. On a misprediction, the two younger instructions in fetch and decode are flushed. A branch predicted as taken costs one bubble, because its target is only known after decode.
- **Unsupported instructions.** Decode marks an encoding it does not implement as illegal instead of stopping at once. The simulation stops with an error only if that instruction reaches execute, so one fetched down a mispredicted path is flushed like any other, as in a real pipeline.
- **System calls.** `ecall` reads `a0` and `a7`, so it goes through the same hazard checks as any other instruction.

Pipeline register control for each event (`fReg` holds what fetch passes to decode, and so on):

| Event                  | `fReg` | `dReg` | `eReg` | `mReg` |
| ---------------------- | ------ | ------ | ------ | ------ |
| Branch mispredicted    | bubble | bubble | normal | normal |
| Load-use hazard        | stall  | stall  | bubble | normal |
| Branch predicted taken | bubble | normal | normal | normal |

### Branch prediction

| Flag    | Strategy                        | Prediction                                                              |
| ------- | ------------------------------- | ----------------------------------------------------------------------- |
| `AT`    | Always Taken                    | Every branch is taken                                                   |
| `NT`    | Always Not Taken                | No branch is taken                                                      |
| `BTFNT` | Backward Taken, Forward Not Taken | Backward branches (usually loops) are taken, forward branches are not |
| `BPB`   | Branch Prediction Buffer        | 2-bit saturating counter per entry, as described below                  |

The `BPB` predictor keeps a 4096-entry table indexed by the branch address. Each entry is a 2-bit counter that starts at *weak taken*, so a branch has to be mispredicted twice in a row before the prediction flips:

![2-bit predictor state machine](doc/state.png)

### Memory and caches

`MemoryManager` models a 32-bit address space with 4 KB pages. It allocates pages on demand through a two-level page table and reports any access to an unmapped address.

All memory accesses, including instruction fetches, go through a unified 3-level cache hierarchy. All levels use 64-byte blocks, 8-way associativity, LRU replacement, write-back and write-allocate. Only loads and stores are charged extra cycles, depending on which level serves them:

| Level       | Size   | Extra cycles when the access is served here |
| ----------- | ------ | ------------------------------------------- |
| L1          | 32 KB  | 0                                           |
| L2          | 256 KB | 8                                           |
| L3          | 8 MB   | 20                                          |
| Main memory | n/a    | 100                                         |

Statistics for each level are printed when the program exits. Accesses are counted per byte, so a 4-byte load counts as four accesses. The test programs fit entirely in L1, so nearly all of their misses are cold misses.

### Program loading and system calls

ELF files are parsed with the header-only [ELFIO](https://github.com/serge1/ELFIO) library in `include/elfio/`. Each segment is copied into simulated memory (with zero fill for `.bss`), the PC is set to the entry point and a 4 MB stack is placed below `0x80000000`.

Programs use a small custom system-call interface instead of the Linux one: `a7` holds the call number and `a0` holds the argument or the return value. The C wrappers are in `test/lib.c`, so test programs are compiled together with it.

| `a7` | Call           | Wrapper in `test/lib.c`        |
| ---- | -------------- | ------------------------------ |
| 0    | Print string   | `void print_s(const char *s)`  |
| 1    | Print char     | `void print_c(char c)`         |
| 2    | Print integer  | `void print_d(int n)`          |
| 3    | Exit           | `void exit_proc()`             |
| 4    | Read char      | `char read_char()`             |
| 5    | Read integer   | `long long read_num()`         |

Call 93, the exit call that the C library's `exit()` uses, also ends the program, so returning from `main` stops cleanly too.

## Tests and results

The seven test programs are C sources in `test/`, with prebuilt binaries in `riscv-elf/`:

| Program           | What it checks                                  |
| ----------------- | ----------------------------------------------- |
| `helloworld`      | Minimal program                                 |
| `test_arithmetic` | Arithmetic instructions                         |
| `test_branch`     | Conditionals and loops                          |
| `test_syscall`    | Every system call (reads a number and a character from stdin) |
| `quicksort`       | Quicksort on 10 and 100 elements                |
| `matrixmulti`     | 10×10 matrix multiplication                     |
| `ackermann`       | Ackermann function (deep recursion)             |

### Running the tests

```
./run-tests.sh                    # uses build/Simulator
./run-tests.sh path/to/Simulator  # or point it at another build
```

The script runs each program under all four prediction strategies (28 runs) and compares its output with `test/expected/`. The expected outputs come from compiling the same C programs natively and running them on the host, so they do not depend on the simulator. `test_syscall` reads its input from `test/test_syscall.in`.

### Results

CPI and branch prediction accuracy by strategy (CPI includes cache latency):

| Program | Instructions | CPI (NT) | CPI (2-bit) | Always Taken | Always Not Taken | BTFNT | 2-bit (BPB) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `helloworld` | 572 | 1.862 | 1.705 | 93.0% | 7.0% | 91.2% | 93.0% |
| `test_arithmetic` | 936 | 1.686 | 1.592 | 79.9% | 20.1% | 88.0% | 82.6% |
| `test_branch` | 1,216 | 1.572 | 1.492 | 91.0% | 9.0% | 89.5% | 91.0% |
| `test_syscall` | 775 | 1.716 | 1.604 | 92.1% | 7.9% | 93.9% | 92.1% |
| `quicksort` | 110,673 | 1.404 | 1.358 | 51.2% | 48.8% | 95.1% | 95.9% |
| `matrixmulti` | 228,025 | 1.418 | 1.416 | 62.4% | 37.6% | 63.3% | 62.8% |
| `ackermann` | 431,337 | 1.336 | 1.309 | 49.7% | 50.3% | 50.7% | 96.0% |

With the 2-bit predictor, the seven programs run 773,534 instructions in 1,043,114 cycles, an overall CPI of 1.35.

What the branch results show:

- **quicksort:** both the 2-bit predictor and BTFNT reach about 95%, up from about 50% for the static strategies. Its long loops make both history and loop direction reliable guides.
- **ackermann:** only the 2-bit predictor does well (96%). The program has no loops, only recursion, so branch direction says nothing and BTFNT stays near 50%.
- **matrixmulti:** every strategy stays near 63%, because its loops are only 10 iterations long.
- **Short programs** such as `helloworld`: C library startup and exit code makes up a large share of their instructions, and most of their branches are taken. Always Taken and the 2-bit predictor, which starts at *weak taken*, reach 80–93%, while Always Not Taken gets only 7–20% right and pays for it in CPI.

### Rebuilding the test programs

The binaries in `riscv-elf/` were built with [xPack RISC-V Embedded GCC](https://xpack-dev-tools.github.io/riscv-none-elf-gcc-xpack/) 15.2.0. Any bare-metal RISC-V GCC works as long as its C library and `libgcc` are also built for plain RV64I. Otherwise the linked library code uses compressed and other extension instructions that the simulator does not support. The xPack toolchain ships such a build (the `rv64i/lp64` multilib) and needs no installation: download the archive for your platform from its releases page and unpack it.

Then run:

```
RISCV_PREFIX=/path/to/xpack-riscv-none-elf-gcc-15.2.0-1/bin/riscv-none-elf- ./build-riscv-elfs.sh
```

`RISCV_PREFIX` can be left out if the tools are on your `PATH`. The script compiles every program in `test/` with `-march=rv64i -mabi=lp64` (no optimization) and strips debug information, which only records file paths from the machine the libraries were built on.

## Limitations

- Only the custom system calls above are supported, so it cannot run ordinary Linux binaries.
- The address space is limited to 32 bits.
- There is no support for the compressed (C), floating-point (F/D) or atomic (A) extensions. The M extension is only partly supported (`MUL`, `MULH`, `DIV`, `REM`).
- This is a learning tool, not a complete emulator. For full RISC-V emulation use QEMU or Spike.

## Project structure

```
src/
  Main.cpp               Entry point: argument parsing, ELF loading, cache setup
  Simulator.h/.cpp       Pipeline stages, instruction decoding, hazard handling, statistics
  BranchPredictor.h/.cpp The four branch prediction strategies
  Cache.h/.cpp           Set-associative cache with LRU and write-back
  MemoryManager.h/.cpp   Paged simulated memory
  Debug.h                Debug print helper
include/elfio/           ELFIO library for reading ELF files
test/                    Test programs in C and the system-call library (lib.c, lib.h)
  expected/              Expected output of each test program
riscv-elf/               Prebuilt RISC-V binaries of the test programs
doc/                     Diagrams used in this README
run-tests.sh             Runs all tests and checks their output
build-riscv-elfs.sh      Rebuilds riscv-elf/ from test/
```

## License

MIT. See [LICENSE](LICENSE). The ELFIO library in `include/elfio/` is also MIT licensed (© Serge Lamikhov-Center).
