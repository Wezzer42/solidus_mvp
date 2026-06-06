# Solidus in 3 Minutes

**Mine the economy, not the hardware.**

Most monetary systems use the same asset for both circulation and accumulation.

Solidus explores whether those roles can be separated **without breaking the
economy**.

FLOW is designed for circulation.
PRIME is designed for accumulation and reserve influence.

Public testnet: Base Sepolia. Contract mechanics: [WHITEPAPER.md](./WHITEPAPER.md).

Service-wallet and multisig mechanics are implemented in source and pending the
next upgradeable testnet rollout. Current v3 addresses are legacy direct
deploys that predate the proxy architecture.

---

## The hypothesis

```text
Can circulation and accumulation be separated
without breaking the economy?
```

Solidus is a live test of that question — not a claim that the answer is yes.

---

## What problem?

Solidus targets two problems in how on-chain money is usually built.

### 1. Money functions are collapsed into one token

A single asset is asked to be everything at once: unit of account, means of
payment, store of value, and sometimes governance or yield rights.

That mixes **circulation** with **reserve influence**. People can hoard the same
token they are supposed to spend, and protocol rules cannot treat movement and
accumulation differently.

### 2. Upside is mined outside liquidity use

In most systems, scarcity and reward come from something other than spending:

- **Proof of Work** — hardware and energy
- **Proof of Stake** — locked capital
- **Passive holding** — no cost for keeping balances idle

Liquidity use itself is not the source of scarce upside.

---

## What Solidus does

Solidus answers those two problems with a split design.

### Separate money functions

```text
FLOW    →  circulation and settlement
PRIME   →  reserve influence, earned from activity
Reserve →  protocol buffer (fees + inactivity pressure)
```

- **FLOW** is what moves between people. Fixed supply. Transfer fee feeds Reserve.
- **PRIME** is not a second wallet currency. It represents influence over
  Reserve release. It is earned, held, traded only through FLOW in
  `PrimeMarket`, or burned to redeem FLOW from Reserve.

```text
FLOW moves. PRIME stores reserve influence.
```

### Mine through liquidity use

PRIME is not created from nothing. It is not mined with hardware, stake, or
admin mint.

PRIME is earned only when FLOW **circulates**: you send FLOW to someone else, a
protocol fee leaves active supply and enters the Reserve, and eligible transfer
volume may mint PRIME to the sender.

```text
you send FLOW to someone else
→ fee leaves active circulation → Reserve
→ sender may earn PRIME from eligible transfer volume
```

Circulation is the activity gate. Holding FLOW without moving it does not mint
PRIME. Inactivity pressure eventually moves additional stale FLOW from idle
balances into Reserve — without minting PRIME.

Any nonzero outgoing user transfer resets the sender's inactivity timer.
Receiving FLOW does not count as participation. A wallet's first receipt starts
its initial inactivity period, but later incoming transfers do not reset it.

The full loop:

```text
move FLOW → earn PRIME → redeem or trade PRIME → FLOW returns to circulation
```

Reserve is protocol state, not a user wallet. It releases FLOW only through
budget-limited PRIME redemption.

The open question is whether that split — **separate functions** plus **mining
through use** — can sustain a closed loop on a public network without the two
roles collapsing back into one.

---

## How it works (one loop)

```text
   FLOW
    ↓  you send FLOW to someone else
 Activity
    ↓  0.1% fee → Reserve; sender may earn PRIME
  PRIME
    ↓  capped supply; non-transferable wallet-to-wallet
 Reserve power
    ↓  redeem PRIME for FLOW from Reserve (signal + budget limited)
   FLOW
```

1. **Use FLOW** — transfer between wallets (0.1% fee goes to Reserve).
2. **Earn PRIME** — eligible transfer volume mints PRIME to the sender; rate falls as cap fills.
3. **Hold or trade PRIME** — sell/buy via FLOW in `PrimeMarket`, or redeem.
4. **Redeem** — burn PRIME, receive FLOW from Reserve (amount depends on reserve size, PRIME share, signals, and block budget).

Self-transfers are forbidden. Sending FLOW to yourself does not count as circulation.

---

## The two tokens

| | FLOW | PRIME |
|--|------|-------|
| Role | Money in motion | Reserve influence |
| Supply | Fixed 10B | Capped 1.2B |
| Transfer | Wallet-to-wallet (with fee) | Only via protocol (market / redeem) |
| How you get it | Faucet, transfers, redeem | Earned from FLOW activity |

**Tagline:** FLOW moves. PRIME stores reserve influence.

### Faucet exception

The Base Sepolia faucet is not an economic participant. It starts with a fixed
FLOW allocation and can only distribute it outward. Faucet distributions have
no FLOW fee and emit no PRIME. FLOW and PRIME cannot be sent back to the faucet,
and its restricted status cannot be removed.

---

## Try it (Base Sepolia, v3)

| | Address |
|--|---------|
| FLOW | [`0x8716ee2506f217Fa09978dF9De66Dce1FFC8057d`](https://sepolia.basescan.org/address/0x8716ee2506f217fa09978df9de66dce1ffc8057d) |
| PRIME | [`0x2ae008f3C2F04B989B08eD0ccB222BAA86a32ABE`](https://sepolia.basescan.org/address/0x2ae008f3c2f04b989b08ed0ccb222baa86a32abe) |
| Reserve | [`0xb594e23f28CCC4fe0b5ab3Fc29a3EA50eD410388`](https://sepolia.basescan.org/address/0xb594e23f28ccc4fe0b5ab3fc29a3ea50ed410388) |
| PrimeMarket | [`0x5Ed062d69cE49be159e37a75A657Dbb557539dc4`](https://sepolia.basescan.org/address/0x5ed062d69ce49be159e37a75a657dbb557539dc4) |

Chain ID: `84532`. Protocol: [solidus_mvp](https://github.com/Wezzer42/solidus_mvp). UI: separate **solidus-frontend** repo (faucet + market).

---

## What this is not

- Not a stablecoin
- Not passive yield / staking product
- Not a finished monetary system — live MVP on testnet
- Not audited or immutable yet — pre-audit protocol is **fully upgradeable**
  (logic and parameters via proxy); **post-audit** it transitions to **immutable**
  with upgrades disabled

Read the [whitepaper](./WHITEPAPER.md) for formulas, parameters, and contract rules.
