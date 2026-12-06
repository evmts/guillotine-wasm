// guillotine-wasm host <-> core ABI. The core (build/guillotine.wasm) is
// hand-written WebAssembly text. The host only loads fixtures, links the heavy
// crypto precompiles, measures time and prints results.
//
// Every U256 crossing the boundary is 32 bytes: four little-endian uint64
// limbs, least significant limb first. An address is a U256 below 2^160.
// Byte strings (calldata, code, precompile input/output, keccak digests) are
// raw bytes in their natural order.
#pragma once
#include <stdint.h>

// ---- Linear memory map (one 4 GiB memory, exported as "memory") ----
#define ENV_BASE 0x00010000u // block environment, written by the host
#define TX_BASE 0x00010200u  // transaction, written by the host
#define RES_BASE 0x00010400u // result, written by the core
#define IO_BASE 0x02400000u  // host scratch: calldata, lists, load buffers
#define IO_SIZE 0x01c00000u  // 28 MiB

// ENV block. U256 fields unless noted.
#define ENV_ORIGIN (ENV_BASE + 0x000)
#define ENV_GASPRICE (ENV_BASE + 0x020) // effective price; tx_run overwrites it
#define ENV_COINBASE (ENV_BASE + 0x040)
#define ENV_TIMESTAMP (ENV_BASE + 0x060)
#define ENV_NUMBER (ENV_BASE + 0x080)
#define ENV_PREVRANDAO (ENV_BASE + 0x0a0) // currentDifficulty before Paris
#define ENV_GASLIMIT (ENV_BASE + 0x0c0)
#define ENV_CHAINID (ENV_BASE + 0x0e0)
#define ENV_BASEFEE (ENV_BASE + 0x100)
#define ENV_BLOBBASEFEE (ENV_BASE + 0x120)
#define ENV_EXCESS_BLOB_GAS (ENV_BASE + 0x140) // input of env_blobfee()
#define ENV_FORK (ENV_BASE + 0x160)           // i32, enum Fork
#define ENV_TIER_MODE (ENV_BASE + 0x164)      // i32: 0 adaptive, 1 Tier 0 only, 2 Tier 1 forced
#define ENV_BLOCKHASH_MODE (ENV_BASE + 0x168) // i32: 0 BLOCKHASH = 0, 1 keccak(decimal(number))
#define ENV_NBLOBHASH (ENV_BASE + 0x16c)      // i32, set by tx_run from the TX block
#define ENV_BLOBHASH_PTR (ENV_BASE + 0x170)   // i32
#define ENV_TRACE_MODE (ENV_BASE + 0x174)     // i32, trace build only: 1 steps, 2 dispatch profile, 3 raw ops

enum Fork {
  Frontier, Homestead, Tangerine, Spurious, Byzantium, Constantinople,
  Petersburg, Istanbul, Berlin, London, Paris, Shanghai, Cancun, Prague, Osaka
};

// TX block.
#define TX_TYPE (TX_BASE + 0x000)  // i32 0..4
#define TX_FLAGS (TX_BASE + 0x004) // i32, TXF_* bits
#define TX_GAS_LIMIT (TX_BASE + 0x008)
#define TX_NONCE (TX_BASE + 0x028)
#define TX_TO (TX_BASE + 0x048)
#define TX_VALUE (TX_BASE + 0x068)
#define TX_MAX_FEE (TX_BASE + 0x088) // gasPrice for types 0 and 1
#define TX_TIP (TX_BASE + 0x0a8)     // same as TX_MAX_FEE for types 0 and 1
#define TX_MAX_BLOB_FEE (TX_BASE + 0x0c8)
#define TX_CHAIN_ID (TX_BASE + 0x0e8)
#define TX_SENDER (TX_BASE + 0x108)
#define TX_DATA_PTR (TX_BASE + 0x128) // i32
#define TX_DATA_LEN (TX_BASE + 0x12c) // i32
#define TX_AL_PTR (TX_BASE + 0x130)   // i32, access list records
#define TX_AL_COUNT (TX_BASE + 0x134) // i32, number of address records
#define TX_AUTH_PTR (TX_BASE + 0x138) // i32, AUTH_SIZE-byte records
#define TX_AUTH_COUNT (TX_BASE + 0x13c)
#define TX_BLOB_PTR (TX_BASE + 0x140) // i32, U256 versioned hashes
#define TX_BLOB_COUNT (TX_BASE + 0x144)

#define TXF_CREATE 1u       // no "to": contract creation
#define TXF_HAS_CHAIN_ID 2u // the fixture names a chainId
#define TXF_SIG_OK 4u       // the host recovered TX_SENDER from txbytes
#define TXF_HAS_AUTH 8u     // authorizationList present (possibly empty)
#define TXF_HAS_BLOBS 16u   // blobVersionedHashes present (possibly empty)

// Access list record: address U256, key count uint64, then that many U256 keys.
// Authorization record:
#define AUTH_CHAIN_ID 0 // U256
#define AUTH_ADDRESS 32 // U256
#define AUTH_SIGNER 64  // U256, recovered by the host
#define AUTH_NONCE 96   // uint64
#define AUTH_VALID 104  // i32: signature recovered, y <= 1, s low, nonce < 2^64-1
#define AUTH_SIZE 112

// RESULT block.
#define RES_STATUS (RES_BASE + 0x00)   // i32: 1 success, 0 failure, -1 revert
#define RES_ERROR (RES_BASE + 0x04)    // i32: enum TxError (tx_run only)
#define RES_GAS_LEFT (RES_BASE + 0x08) // i64
#define RES_GAS_USED (RES_BASE + 0x10) // i64, after refund and floor
#define RES_OUT_PTR (RES_BASE + 0x18)  // i32
#define RES_OUT_LEN (RES_BASE + 0x1c)  // i32
#define RES_LOGS_PTR (RES_BASE + 0x20) // i32: concatenated RLP log items
#define RES_LOGS_LEN (RES_BASE + 0x24) // i32
#define RES_REFUND (RES_BASE + 0x28)   // i64
#define RES_PRE_LEN (RES_BASE + 0x40)  // i32: output length, written by the precompile import

// tx_run() return value and RES_ERROR. Order matches the checks.
enum TxError {
  TX_OK,
  TX_TYPE_4_TX_PRE_FORK,
  TX_TYPE_3_TX_PRE_FORK,
  TX_TYPE_2_TX_PRE_FORK,
  TX_TYPE_1_TX_PRE_FORK,
  TX_INVALID_CHAINID,
  TX_INVALID_SIGNATURE_VRS,
  TX_TYPE_4_TX_CONTRACT_CREATION,
  TX_TYPE_4_EMPTY_AUTHORIZATION_LIST,
  TX_TYPE_3_TX_CONTRACT_CREATION,
  TX_GAS_LIMIT_EXCEEDS_MAXIMUM,
  TX_GAS_ALLOWANCE_EXCEEDED,
  TX_SENDER_NOT_EOA,
  TX_NONCE_MISMATCH_TOO_HIGH,
  TX_NONCE_MISMATCH_TOO_LOW,
  TX_NONCE_IS_MAX,
  TX_INITCODE_SIZE_EXCEEDED,
  TX_PRIORITY_GREATER_THAN_MAX_FEE_PER_GAS,
  TX_INSUFFICIENT_MAX_FEE_PER_GAS,
  TX_TYPE_3_TX_ZERO_BLOBS,
  TX_TYPE_3_TX_BLOB_COUNT_EXCEEDED,
  TX_INSUFFICIENT_MAX_FEE_PER_BLOB_GAS,
  TX_TYPE_3_TX_INVALID_BLOB_VERSIONED_HASH,
  TX_INTRINSIC_GAS_TOO_LOW,
  TX_INTRINSIC_GAS_BELOW_FLOOR_GAS_COST,
  TX_INSUFFICIENT_ACCOUNT_FUNDS,
  TX_ERROR_COUNT
};

// ---- State records the host reads to build the state root ----
// acct_count()/acct_at(i) and slot_count()/slot_at(i) return record pointers.
#define A_ADDR 0       // U256
#define A_BALANCE 32   // U256
#define A_NONCE 64     // uint64
#define A_CODE 72      // i32 code object pointer, 0 when the account has no code
#define A_EXISTS 76    // u8
#define A_WARM 77      // u8
#define A_CREATED 78   // u8
#define A_DESTROYED 79 // u8
#define A_TOUCHED 80   // u8
#define A_SLOTS 84     // i32 head of this account's slot list, 0 when empty
#define A_SIZE 96
#define S_KEY 0        // U256
#define S_VALUE 32     // U256
#define S_ORIGINAL 64  // U256
#define S_TRANSIENT 96 // U256
#define S_ACCT 128     // i32 account record pointer
#define S_WARM 132     // u8
#define S_NEXT 136     // i32 next slot of the same account, 0 at the end
#define S_SIZE 144
#define C_LEN 0    // i32 code length; the bytes start at C_BYTES
#define C_BYTES 64 // code bytes, followed by at least 64 zero bytes

// ---- Exports ----
//   memory
//   init()                 reset everything; reads ENV_FORK and ENV_TIER_MODE
//   world_reset()          drop accounts, slots, journal and logs; keep the code cache and its schedules
//   env_blobfee()          ENV_BLOBBASEFEE = fake_exponential(ENV_EXCESS_BLOB_GAS) for ENV_FORK
//   acct_load(addr_ptr, balance_ptr, nonce: i64, code_ptr, code_len) -> acct   pre-state account (exists = 1)
//   slot_load(acct, key_ptr, value_ptr)                                        pre-state slot (value = original)
//   tx_run() -> i32        validate and run the TX block as a full transaction (EEST). Returns enum TxError.
//                          After a rejection the state equals the pre-state.
//   bench_prepare() -> i64 warm the access sets and return gas_limit - intrinsic gas (may be negative)
//   bench_call(gas: i64)   run TX as a message call from TX_SENDER to TX_TO and settle refund and floor.
//                          No nonce, fee or coinbase changes. Fills the RESULT block.
//   bench_prime()          warm benchmarks: give every cached contract that has run a schedule, as if
//                          the node had seen the code before. Regions still compile on their third visit.
//   keccak256(ptr, len, out_ptr)   32 raw digest bytes at out_ptr
//   acct_count() -> i32, acct_at(i) -> ptr, slot_count() -> i32, slot_at(i) -> ptr
//   acct_code_hash(acct, out_ptr)  32 raw digest bytes (the empty hash without code)
//   t_op(op, a_ptr, b_ptr, c_ptr, out_ptr)  unit-test hook: run arithmetic opcode `op` on U256 operands
//                          a (top of stack), b, c and write the U256 result.
//
// ---- Imports (module "host") ----
//   precompile(id: i32, in_ptr: i32, in_len: i32, gas: i64, out_ptr: i32, out_cap: i32) -> i64
//       ids 1, 2, 5..17 and 256. Returns the gas left, or -1 on failure (all gas consumed). Writes the
//       output at out_ptr and its length to RES_PRE_LEN. Reads ENV_FORK for fork-dependent pricing.
//   Trace build (build/guillotine_trace.wasm) only:
//   trace_step(pc: i32, op: i32, gas: i64, cost: i32, depth: i32, stack: i32, n: i32,
//              t0: i64, t1: i64, t2: i64, t3: i64, msize: i32, refund: i64)
//       One call before each opcode in ENV_TRACE_MODE 1. The frame holds n words: words 0..n-2 are the
//       U256 records at stack + 32*i and word n-1, the top, is t0..t3. depth is 0-based.
//   prof(kind: i32, id: i32)
//       kind 0: logical opcode `id` executed (raw pass). 1: scheduled dispatch of handler `id`.
//       2: Tier 0 opcode dispatch. 3: tier promotion. 4: block compiled. 5: JUMPDEST proof.
//       6: region compile begins. 7: region compile ends.

// Handler ids: 0..255 are opcodes, the rest are schedule-only handlers.
// Keep in sync with src/00_header.wat and the names in host/names.h.
#define H_BEGIN 256
#define H_T0NEXT 257
#define H_COUNT 512
