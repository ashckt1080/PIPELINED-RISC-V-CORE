// Minimal riscv-tests environment for this bare RV32IM core.
// There are deliberately no CSR, privilege, trap, or ecall instructions.
#ifndef RISC_REF_RISCV_TEST_H
#define RISC_REF_RISCV_TEST_H

#define RVTEST_RV32U .macro init; .endm
#define RVTEST_RV64U RVTEST_RV32U
#define RVTEST_RV32M RVTEST_RV32U
#define RVTEST_RV64M RVTEST_RV32U

#define TESTNUM gp

#define RVTEST_CODE_BEGIN                                               \
  .section .text.init;                                                  \
  .align 2;                                                             \
  .globl _start;                                                        \
_start:                                                                 \
  li TESTNUM, 0;

#define RVTEST_CODE_END                                                 \
1: j 1b

#define RVTEST_PASS                                                     \
  li TESTNUM, 1;                                                        \
  la t0, tohost;                                                        \
  sw TESTNUM, 0(t0);                                                    \
1: j 1b

#define RVTEST_FAIL                                                     \
1: beqz TESTNUM, 1b;                                                    \
  sll TESTNUM, TESTNUM, 1;                                              \
  or TESTNUM, TESTNUM, 1;                                               \
  la t0, tohost;                                                        \
  sw TESTNUM, 0(t0);                                                    \
2: j 2b

#define EXTRA_DATA
#define RVTEST_DATA_BEGIN                                               \
  .pushsection .tohost,"aw",@progbits;                                 \
  .align 4;                                                             \
  .global tohost;                                                       \
tohost: .word 0;                                                        \
  .global fromhost;                                                     \
fromhost: .word 0;                                                      \
  .popsection;                                                          \
  .align 4;                                                             \
  .global begin_signature;                                              \
begin_signature:

#define RVTEST_DATA_END                                                 \
  .align 4;                                                             \
  .global end_signature;                                                \
end_signature:

#endif

