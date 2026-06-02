# Solidus in 3 Minutes

**Mine the economy, not the hardware.**

Public testnet: Base Sepolia. Full mechanics: [WHITEPAPER.md](./WHITEPAPER.md).

---

## Why Solidus?

Bitcoin rewards hardware. Proof of Stake rewards capital.

Solidus tests whether **economic participation** — moving value between people — can itself become the source of scarce upside.

```text
FLOW  →  circulation  (use it)
PRIME →  accumulation (earn it from activity)
Reserve → pressure buffer (fees + inactivity flow here)
```

This is a **live experiment**, not a finished monetary system.

---

## How it works (one loop)

```text
   FLOW
    ↓  you send FLOW to someone
 Activity
    ↓  small fee → Reserve; you may earn PRIME
  PRIME
    ↓  scarce reserve-power token
 Reserve power
    ↓  redeem PRIME for FLOW (always available in MVP)
   FLOW
```

1. **Use FLOW** — transfer between wallets (0.1% fee goes to Reserve).
2. **Earn PRIME** — circulation mints PRIME; early activity mints more per transfer.
3. **Hold or trade PRIME** — not a normal ERC-20 transfer; trade via FLOW in the market, or redeem.
4. **Redeem** — burn PRIME, receive FLOW from Reserve (floor price depends on scarcity and system activity).

---

## The two tokens

| | FLOW | PRIME |
|--|------|-------|
| Role | Money in motion | Reserve influence |
| Supply | Fixed 10B | Capped 1.2B |
| Transfer | Free | Only via protocol (market / redeem) |
| How you get it | Faucet, transfers, redeem | Earned from FLOW activity |

**Tagline:** FLOW moves. PRIME stores reserve influence.

---

## What we are testing

- Can circulation alone bootstrap a reserve-backed loop?
- Does PRIME scarcity make early participation valuable without hardware mining?
- Does wash trading self-limit as emission fills? (MVP expects yes around ~29% fill)

We document trade-offs openly: founder allocation, bootstrap profitability, and market dynamics are part of the experiment.

---

## Try it (Base Sepolia)

| | |
|--|--|
| FLOW | `0xBC9c05E0397Ab2C52F08a3F86a13541AC5045F60` |
| PRIME | `0x90a0535cB8Fbe144E4b975E4ba8570760074d374` |
| Reserve | `0x7501418DbBC6fBB8a7f60BACd07b02C13786bE66` |
| PrimeMarket | `0xBFcA4aBD77c90E355C6e257cb619F5562c4FeD3f` |

Chain ID: `84532`. UI: `frontend/` in the repo.

---

## What this is not

- Not a stablecoin
- Not passive yield / staking product
- Not “fair for everyone” by design — it is an economic stress test

Read the [whitepaper](./WHITEPAPER.md) for formulas, parameters, and known trade-offs.
