;; ---- Opcode facts ----
;; OPBASE, 8 bytes per opcode: {in:u8, out:u8, since:u8, 0, cost:u16, 0:u16}.
;; `in`/`out` are the words popped and pushed, `since` the first fork that has
;; the opcode (0xff: never), `cost` the static gas. Dynamic gas is charged by
;; the handlers. verify/safety.py checks the bounds and per-fork translation.
(data (i32.const 0x21000)
  "\00\00\00\00\00\00\00\00" ;; 00 STOP: in 0, out 0, since 0, cost 0
  "\02\01\00\00\03\00\00\00" ;; 01 ADD: in 2, out 1, since 0, cost 3
  "\02\01\00\00\05\00\00\00" ;; 02 MUL: in 2, out 1, since 0, cost 5
  "\02\01\00\00\03\00\00\00" ;; 03 SUB: in 2, out 1, since 0, cost 3
  "\02\01\00\00\05\00\00\00" ;; 04 DIV: in 2, out 1, since 0, cost 5
  "\02\01\00\00\05\00\00\00" ;; 05 SDIV: in 2, out 1, since 0, cost 5
  "\02\01\00\00\05\00\00\00" ;; 06 MOD: in 2, out 1, since 0, cost 5
  "\02\01\00\00\05\00\00\00" ;; 07 SMOD: in 2, out 1, since 0, cost 5
  "\03\01\00\00\08\00\00\00" ;; 08 ADDMOD: in 3, out 1, since 0, cost 8
  "\03\01\00\00\08\00\00\00" ;; 09 MULMOD: in 3, out 1, since 0, cost 8
  "\02\01\00\00\0a\00\00\00" ;; 0a EXP: in 2, out 1, since 0, cost 10
  "\02\01\00\00\05\00\00\00" ;; 0b SIGNEXTEND: in 2, out 1, since 0, cost 5
  "\00\00\ff\00\00\00\00\00" ;; 0c undefined
  "\00\00\ff\00\00\00\00\00" ;; 0d undefined
  "\00\00\ff\00\00\00\00\00" ;; 0e undefined
  "\00\00\ff\00\00\00\00\00" ;; 0f undefined
  "\02\01\00\00\03\00\00\00" ;; 10 LT: in 2, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 11 GT: in 2, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 12 SLT: in 2, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 13 SGT: in 2, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 14 EQ: in 2, out 1, since 0, cost 3
  "\01\01\00\00\03\00\00\00" ;; 15 ISZERO: in 1, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 16 AND: in 2, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 17 OR: in 2, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 18 XOR: in 2, out 1, since 0, cost 3
  "\01\01\00\00\03\00\00\00" ;; 19 NOT: in 1, out 1, since 0, cost 3
  "\02\01\00\00\03\00\00\00" ;; 1a BYTE: in 2, out 1, since 0, cost 3
  "\02\01\05\00\03\00\00\00" ;; 1b SHL: in 2, out 1, since 5, cost 3
  "\02\01\05\00\03\00\00\00" ;; 1c SHR: in 2, out 1, since 5, cost 3
  "\02\01\05\00\03\00\00\00" ;; 1d SAR: in 2, out 1, since 5, cost 3
  "\01\01\0e\00\05\00\00\00" ;; 1e CLZ: in 1, out 1, since 14, cost 5
  "\00\00\ff\00\00\00\00\00" ;; 1f undefined
  "\02\01\00\00\1e\00\00\00" ;; 20 KECCAK256: in 2, out 1, since 0, cost 30
  "\00\00\ff\00\00\00\00\00" ;; 21 undefined
  "\00\00\ff\00\00\00\00\00" ;; 22 undefined
  "\00\00\ff\00\00\00\00\00" ;; 23 undefined
  "\00\00\ff\00\00\00\00\00" ;; 24 undefined
  "\00\00\ff\00\00\00\00\00" ;; 25 undefined
  "\00\00\ff\00\00\00\00\00" ;; 26 undefined
  "\00\00\ff\00\00\00\00\00" ;; 27 undefined
  "\00\00\ff\00\00\00\00\00" ;; 28 undefined
  "\00\00\ff\00\00\00\00\00" ;; 29 undefined
  "\00\00\ff\00\00\00\00\00" ;; 2a undefined
  "\00\00\ff\00\00\00\00\00" ;; 2b undefined
  "\00\00\ff\00\00\00\00\00" ;; 2c undefined
  "\00\00\ff\00\00\00\00\00" ;; 2d undefined
  "\00\00\ff\00\00\00\00\00" ;; 2e undefined
  "\00\00\ff\00\00\00\00\00" ;; 2f undefined
  "\00\01\00\00\02\00\00\00" ;; 30 ADDRESS: in 0, out 1, since 0, cost 2
  "\01\01\00\00\00\00\00\00" ;; 31 BALANCE: in 1, out 1, since 0, cost 0
  "\00\01\00\00\02\00\00\00" ;; 32 ORIGIN: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 33 CALLER: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 34 CALLVALUE: in 0, out 1, since 0, cost 2
  "\01\01\00\00\03\00\00\00" ;; 35 CALLDATALOAD: in 1, out 1, since 0, cost 3
  "\00\01\00\00\02\00\00\00" ;; 36 CALLDATASIZE: in 0, out 1, since 0, cost 2
  "\03\00\00\00\03\00\00\00" ;; 37 CALLDATACOPY: in 3, out 0, since 0, cost 3
  "\00\01\00\00\02\00\00\00" ;; 38 CODESIZE: in 0, out 1, since 0, cost 2
  "\03\00\00\00\03\00\00\00" ;; 39 CODECOPY: in 3, out 0, since 0, cost 3
  "\00\01\00\00\02\00\00\00" ;; 3a GASPRICE: in 0, out 1, since 0, cost 2
  "\01\01\00\00\00\00\00\00" ;; 3b EXTCODESIZE: in 1, out 1, since 0, cost 0
  "\04\00\00\00\00\00\00\00" ;; 3c EXTCODECOPY: in 4, out 0, since 0, cost 0
  "\00\01\04\00\02\00\00\00" ;; 3d RETURNDATASIZE: in 0, out 1, since 4, cost 2
  "\03\00\04\00\03\00\00\00" ;; 3e RETURNDATACOPY: in 3, out 0, since 4, cost 3
  "\01\01\05\00\00\00\00\00" ;; 3f EXTCODEHASH: in 1, out 1, since 5, cost 0
  "\01\01\00\00\14\00\00\00" ;; 40 BLOCKHASH: in 1, out 1, since 0, cost 20
  "\00\01\00\00\02\00\00\00" ;; 41 COINBASE: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 42 TIMESTAMP: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 43 NUMBER: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 44 PREVRANDAO: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 45 GASLIMIT: in 0, out 1, since 0, cost 2
  "\00\01\07\00\02\00\00\00" ;; 46 CHAINID: in 0, out 1, since 7, cost 2
  "\00\01\07\00\05\00\00\00" ;; 47 SELFBALANCE: in 0, out 1, since 7, cost 5
  "\00\01\09\00\02\00\00\00" ;; 48 BASEFEE: in 0, out 1, since 9, cost 2
  "\01\01\0c\00\03\00\00\00" ;; 49 BLOBHASH: in 1, out 1, since 12, cost 3
  "\00\01\0c\00\02\00\00\00" ;; 4a BLOBBASEFEE: in 0, out 1, since 12, cost 2
  "\00\00\ff\00\00\00\00\00" ;; 4b undefined
  "\00\00\ff\00\00\00\00\00" ;; 4c undefined
  "\00\00\ff\00\00\00\00\00" ;; 4d undefined
  "\00\00\ff\00\00\00\00\00" ;; 4e undefined
  "\00\00\ff\00\00\00\00\00" ;; 4f undefined
  "\01\00\00\00\02\00\00\00" ;; 50 POP: in 1, out 0, since 0, cost 2
  "\01\01\00\00\03\00\00\00" ;; 51 MLOAD: in 1, out 1, since 0, cost 3
  "\02\00\00\00\03\00\00\00" ;; 52 MSTORE: in 2, out 0, since 0, cost 3
  "\02\00\00\00\03\00\00\00" ;; 53 MSTORE8: in 2, out 0, since 0, cost 3
  "\01\01\00\00\00\00\00\00" ;; 54 SLOAD: in 1, out 1, since 0, cost 0
  "\02\00\00\00\00\00\00\00" ;; 55 SSTORE: in 2, out 0, since 0, cost 0
  "\01\00\00\00\08\00\00\00" ;; 56 JUMP: in 1, out 0, since 0, cost 8
  "\02\00\00\00\0a\00\00\00" ;; 57 JUMPI: in 2, out 0, since 0, cost 10
  "\00\01\00\00\02\00\00\00" ;; 58 PC: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 59 MSIZE: in 0, out 1, since 0, cost 2
  "\00\01\00\00\02\00\00\00" ;; 5a GAS: in 0, out 1, since 0, cost 2
  "\00\00\00\00\01\00\00\00" ;; 5b JUMPDEST: in 0, out 0, since 0, cost 1
  "\01\01\0c\00\64\00\00\00" ;; 5c TLOAD: in 1, out 1, since 12, cost 100
  "\02\00\0c\00\64\00\00\00" ;; 5d TSTORE: in 2, out 0, since 12, cost 100
  "\03\00\0c\00\03\00\00\00" ;; 5e MCOPY: in 3, out 0, since 12, cost 3
  "\00\01\0b\00\02\00\00\00" ;; 5f PUSH0: in 0, out 1, since 11, cost 2
  "\00\01\00\00\03\00\00\00" ;; 60 PUSH1: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 61 PUSH2: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 62 PUSH3: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 63 PUSH4: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 64 PUSH5: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 65 PUSH6: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 66 PUSH7: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 67 PUSH8: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 68 PUSH9: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 69 PUSH10: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 6a PUSH11: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 6b PUSH12: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 6c PUSH13: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 6d PUSH14: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 6e PUSH15: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 6f PUSH16: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 70 PUSH17: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 71 PUSH18: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 72 PUSH19: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 73 PUSH20: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 74 PUSH21: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 75 PUSH22: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 76 PUSH23: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 77 PUSH24: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 78 PUSH25: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 79 PUSH26: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 7a PUSH27: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 7b PUSH28: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 7c PUSH29: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 7d PUSH30: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 7e PUSH31: in 0, out 1, since 0, cost 3
  "\00\01\00\00\03\00\00\00" ;; 7f PUSH32: in 0, out 1, since 0, cost 3
  "\01\02\00\00\03\00\00\00" ;; 80 DUP1: in 1, out 2, since 0, cost 3
  "\02\03\00\00\03\00\00\00" ;; 81 DUP2: in 2, out 3, since 0, cost 3
  "\03\04\00\00\03\00\00\00" ;; 82 DUP3: in 3, out 4, since 0, cost 3
  "\04\05\00\00\03\00\00\00" ;; 83 DUP4: in 4, out 5, since 0, cost 3
  "\05\06\00\00\03\00\00\00" ;; 84 DUP5: in 5, out 6, since 0, cost 3
  "\06\07\00\00\03\00\00\00" ;; 85 DUP6: in 6, out 7, since 0, cost 3
  "\07\08\00\00\03\00\00\00" ;; 86 DUP7: in 7, out 8, since 0, cost 3
  "\08\09\00\00\03\00\00\00" ;; 87 DUP8: in 8, out 9, since 0, cost 3
  "\09\0a\00\00\03\00\00\00" ;; 88 DUP9: in 9, out 10, since 0, cost 3
  "\0a\0b\00\00\03\00\00\00" ;; 89 DUP10: in 10, out 11, since 0, cost 3
  "\0b\0c\00\00\03\00\00\00" ;; 8a DUP11: in 11, out 12, since 0, cost 3
  "\0c\0d\00\00\03\00\00\00" ;; 8b DUP12: in 12, out 13, since 0, cost 3
  "\0d\0e\00\00\03\00\00\00" ;; 8c DUP13: in 13, out 14, since 0, cost 3
  "\0e\0f\00\00\03\00\00\00" ;; 8d DUP14: in 14, out 15, since 0, cost 3
  "\0f\10\00\00\03\00\00\00" ;; 8e DUP15: in 15, out 16, since 0, cost 3
  "\10\11\00\00\03\00\00\00" ;; 8f DUP16: in 16, out 17, since 0, cost 3
  "\02\02\00\00\03\00\00\00" ;; 90 SWAP1: in 2, out 2, since 0, cost 3
  "\03\03\00\00\03\00\00\00" ;; 91 SWAP2: in 3, out 3, since 0, cost 3
  "\04\04\00\00\03\00\00\00" ;; 92 SWAP3: in 4, out 4, since 0, cost 3
  "\05\05\00\00\03\00\00\00" ;; 93 SWAP4: in 5, out 5, since 0, cost 3
  "\06\06\00\00\03\00\00\00" ;; 94 SWAP5: in 6, out 6, since 0, cost 3
  "\07\07\00\00\03\00\00\00" ;; 95 SWAP6: in 7, out 7, since 0, cost 3
  "\08\08\00\00\03\00\00\00" ;; 96 SWAP7: in 8, out 8, since 0, cost 3
  "\09\09\00\00\03\00\00\00" ;; 97 SWAP8: in 9, out 9, since 0, cost 3
  "\0a\0a\00\00\03\00\00\00" ;; 98 SWAP9: in 10, out 10, since 0, cost 3
  "\0b\0b\00\00\03\00\00\00" ;; 99 SWAP10: in 11, out 11, since 0, cost 3
  "\0c\0c\00\00\03\00\00\00" ;; 9a SWAP11: in 12, out 12, since 0, cost 3
  "\0d\0d\00\00\03\00\00\00" ;; 9b SWAP12: in 13, out 13, since 0, cost 3
  "\0e\0e\00\00\03\00\00\00" ;; 9c SWAP13: in 14, out 14, since 0, cost 3
  "\0f\0f\00\00\03\00\00\00" ;; 9d SWAP14: in 15, out 15, since 0, cost 3
  "\10\10\00\00\03\00\00\00" ;; 9e SWAP15: in 16, out 16, since 0, cost 3
  "\11\11\00\00\03\00\00\00" ;; 9f SWAP16: in 17, out 17, since 0, cost 3
  "\02\00\00\00\00\00\00\00" ;; a0 LOG0: in 2, out 0, since 0, cost 0
  "\03\00\00\00\00\00\00\00" ;; a1 LOG1: in 3, out 0, since 0, cost 0
  "\04\00\00\00\00\00\00\00" ;; a2 LOG2: in 4, out 0, since 0, cost 0
  "\05\00\00\00\00\00\00\00" ;; a3 LOG3: in 5, out 0, since 0, cost 0
  "\06\00\00\00\00\00\00\00" ;; a4 LOG4: in 6, out 0, since 0, cost 0
  "\00\00\ff\00\00\00\00\00" ;; a5 undefined
  "\00\00\ff\00\00\00\00\00" ;; a6 undefined
  "\00\00\ff\00\00\00\00\00" ;; a7 undefined
  "\00\00\ff\00\00\00\00\00" ;; a8 undefined
  "\00\00\ff\00\00\00\00\00" ;; a9 undefined
  "\00\00\ff\00\00\00\00\00" ;; aa undefined
  "\00\00\ff\00\00\00\00\00" ;; ab undefined
  "\00\00\ff\00\00\00\00\00" ;; ac undefined
  "\00\00\ff\00\00\00\00\00" ;; ad undefined
  "\00\00\ff\00\00\00\00\00" ;; ae undefined
  "\00\00\ff\00\00\00\00\00" ;; af undefined
  "\00\00\ff\00\00\00\00\00" ;; b0 undefined
  "\00\00\ff\00\00\00\00\00" ;; b1 undefined
  "\00\00\ff\00\00\00\00\00" ;; b2 undefined
  "\00\00\ff\00\00\00\00\00" ;; b3 undefined
  "\00\00\ff\00\00\00\00\00" ;; b4 undefined
  "\00\00\ff\00\00\00\00\00" ;; b5 undefined
  "\00\00\ff\00\00\00\00\00" ;; b6 undefined
  "\00\00\ff\00\00\00\00\00" ;; b7 undefined
  "\00\00\ff\00\00\00\00\00" ;; b8 undefined
  "\00\00\ff\00\00\00\00\00" ;; b9 undefined
  "\00\00\ff\00\00\00\00\00" ;; ba undefined
  "\00\00\ff\00\00\00\00\00" ;; bb undefined
  "\00\00\ff\00\00\00\00\00" ;; bc undefined
  "\00\00\ff\00\00\00\00\00" ;; bd undefined
  "\00\00\ff\00\00\00\00\00" ;; be undefined
  "\00\00\ff\00\00\00\00\00" ;; bf undefined
  "\00\00\ff\00\00\00\00\00" ;; c0 undefined
  "\00\00\ff\00\00\00\00\00" ;; c1 undefined
  "\00\00\ff\00\00\00\00\00" ;; c2 undefined
  "\00\00\ff\00\00\00\00\00" ;; c3 undefined
  "\00\00\ff\00\00\00\00\00" ;; c4 undefined
  "\00\00\ff\00\00\00\00\00" ;; c5 undefined
  "\00\00\ff\00\00\00\00\00" ;; c6 undefined
  "\00\00\ff\00\00\00\00\00" ;; c7 undefined
  "\00\00\ff\00\00\00\00\00" ;; c8 undefined
  "\00\00\ff\00\00\00\00\00" ;; c9 undefined
  "\00\00\ff\00\00\00\00\00" ;; ca undefined
  "\00\00\ff\00\00\00\00\00" ;; cb undefined
  "\00\00\ff\00\00\00\00\00" ;; cc undefined
  "\00\00\ff\00\00\00\00\00" ;; cd undefined
  "\00\00\ff\00\00\00\00\00" ;; ce undefined
  "\00\00\ff\00\00\00\00\00" ;; cf undefined
  "\00\00\ff\00\00\00\00\00" ;; d0 undefined
  "\00\00\ff\00\00\00\00\00" ;; d1 undefined
  "\00\00\ff\00\00\00\00\00" ;; d2 undefined
  "\00\00\ff\00\00\00\00\00" ;; d3 undefined
  "\00\00\ff\00\00\00\00\00" ;; d4 undefined
  "\00\00\ff\00\00\00\00\00" ;; d5 undefined
  "\00\00\ff\00\00\00\00\00" ;; d6 undefined
  "\00\00\ff\00\00\00\00\00" ;; d7 undefined
  "\00\00\ff\00\00\00\00\00" ;; d8 undefined
  "\00\00\ff\00\00\00\00\00" ;; d9 undefined
  "\00\00\ff\00\00\00\00\00" ;; da undefined
  "\00\00\ff\00\00\00\00\00" ;; db undefined
  "\00\00\ff\00\00\00\00\00" ;; dc undefined
  "\00\00\ff\00\00\00\00\00" ;; dd undefined
  "\00\00\ff\00\00\00\00\00" ;; de undefined
  "\00\00\ff\00\00\00\00\00" ;; df undefined
  "\00\00\ff\00\00\00\00\00" ;; e0 undefined
  "\00\00\ff\00\00\00\00\00" ;; e1 undefined
  "\00\00\ff\00\00\00\00\00" ;; e2 undefined
  "\00\00\ff\00\00\00\00\00" ;; e3 undefined
  "\00\00\ff\00\00\00\00\00" ;; e4 undefined
  "\00\00\ff\00\00\00\00\00" ;; e5 undefined
  "\00\00\ff\00\00\00\00\00" ;; e6 undefined
  "\00\00\ff\00\00\00\00\00" ;; e7 undefined
  "\00\00\ff\00\00\00\00\00" ;; e8 undefined
  "\00\00\ff\00\00\00\00\00" ;; e9 undefined
  "\00\00\ff\00\00\00\00\00" ;; ea undefined
  "\00\00\ff\00\00\00\00\00" ;; eb undefined
  "\00\00\ff\00\00\00\00\00" ;; ec undefined
  "\00\00\ff\00\00\00\00\00" ;; ed undefined
  "\00\00\ff\00\00\00\00\00" ;; ee undefined
  "\00\00\ff\00\00\00\00\00" ;; ef undefined
  "\03\01\00\00\00\7d\00\00" ;; f0 CREATE: in 3, out 1, since 0, cost 32000
  "\07\01\00\00\00\00\00\00" ;; f1 CALL: in 7, out 1, since 0, cost 0
  "\07\01\00\00\00\00\00\00" ;; f2 CALLCODE: in 7, out 1, since 0, cost 0
  "\02\00\00\00\00\00\00\00" ;; f3 RETURN: in 2, out 0, since 0, cost 0
  "\06\01\01\00\00\00\00\00" ;; f4 DELEGATECALL: in 6, out 1, since 1, cost 0
  "\04\01\05\00\00\7d\00\00" ;; f5 CREATE2: in 4, out 1, since 5, cost 32000
  "\00\00\ff\00\00\00\00\00" ;; f6 undefined
  "\00\00\ff\00\00\00\00\00" ;; f7 undefined
  "\00\00\ff\00\00\00\00\00" ;; f8 undefined
  "\00\00\ff\00\00\00\00\00" ;; f9 undefined
  "\06\01\04\00\00\00\00\00" ;; fa STATICCALL: in 6, out 1, since 4, cost 0
  "\00\00\ff\00\00\00\00\00" ;; fb undefined
  "\00\00\ff\00\00\00\00\00" ;; fc undefined
  "\02\00\04\00\00\00\00\00" ;; fd REVERT: in 2, out 0, since 4, cost 0
  "\00\00\ff\00\00\00\00\00" ;; fe undefined
  "\01\00\00\00\00\00\00\00" ;; ff SELFDESTRUCT: in 1, out 0, since 0, cost 0
)

;; Build OPTAB for the active fork: {need:u16, span:u16, cost:u16, delta:i16}.
;; An opcode is legal at stack depth n exactly when n - need <= span as
;; unsigned 32-bit values: need = in, span = 1024 - max(out - in, 0) - in.
;; Opcodes the fork lacks get need = 0xffff, which no depth satisfies.
(func $init_tables
  (local $op i32) (local $b i32) (local $o i32) (local $in i32) (local $out i32) (local $grow i32)
  (loop $each
    (local.set $b (i32.add (i32.const 0x21000) (i32.shl (local.get $op) (i32.const 3))))
    (local.set $o (i32.add (global.get $OPTAB) (i32.shl (local.get $op) (i32.const 3))))
    (if (i32.gt_u (i32.load8_u offset=2 (local.get $b)) (global.get $fork))
      (then (i64.store (local.get $o) (i64.const 0xffff)))
      (else
        (local.set $in (i32.load8_u (local.get $b)))
        (local.set $out (i32.load8_u offset=1 (local.get $b)))
        (local.set $grow (select (i32.sub (local.get $out) (local.get $in)) (i32.const 0)
          (i32.gt_u (local.get $out) (local.get $in))))
        (i32.store16 (local.get $o) (local.get $in))
        (i32.store16 offset=2 (local.get $o)
          (i32.sub (i32.sub (i32.const 1024) (local.get $grow)) (local.get $in)))
        (i32.store16 offset=4 (local.get $o) (i32.load16_u offset=4 (local.get $b)))
        (i32.store16 offset=6 (local.get $o) (i32.sub (local.get $out) (local.get $in)))))
    (local.set $op (i32.add (local.get $op) (i32.const 1)))
    (br_if $each (i32.lt_u (local.get $op) (i32.const 256)))))
