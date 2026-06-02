# Solidus

Repository is split into two working parts:

- `mvp` (protocol): Solidity contracts, deployment scripts, and Forge tests;
- `frontend`: Next.js app for faucet, transfers, PRIME market, and test swaps.

## MVP (protocol)

Contracts:

- `src/FlowToken.sol`: ERC-20 compatible FLOW with fixed supply, transfer fees, activity refresh, and inactivity pressure collection.
- `src/PrimeToken.sol`: non-transferable PRIME. Arbitrary `transfer`, `transferFrom`, and `approve` revert.
- `src/Reserve.sol`: holds FLOW reserve balances and releases FLOW through bounded PRIME redemption.
- `src/PrimeMarket.sol`: FLOW-settlement surface for user-to-user PRIME exchange and redemption routing.

Core deployment parameters in `script/DeploySolidus.s.sol`:

- `FLOW max supply`: `10,000,000,000 FLOW`
- `PRIME cap`: `1,200,000,000 PRIME`
- `owner genesis PRIME allocation`: `20%` of cap (`240,000,000 PRIME`)
- `owner allocation emission treatment`: excluded from public PRIME emission saturation math
- `FLOW transfer fee`: `0.10%`
- `inactivity pressure`: `1.00%` after `30 days`
- `max redeem active ratio`: `90% active FLOW`
- `min redeem active ratio`: `40% active FLOW`
- `max release per redemption`: `2.50%` of reserve
- `max claim`: `5 FLOW` per `1 PRIME`
- `PRIME emission`: aggressive bootstrap preset with asymptotic saturation power `4`

Safety mechanics:

- reserve redemption supports `minFlowOut`;
- reserve release budget is enforced per block;
- `saturationPower` is bounded to prevent transfer-path gas griefing;
- owner genesis PRIME is inside the cap, but does not compress public circulation rewards;
- user FLOW transfers directly to Reserve are forbidden;
- owner-only reserve seeding exists for launch/test liquidity and does not emit PRIME;
- P2P PRIME exchange burns seller PRIME and mints buyer PRIME through `PrimeMarket`;
- FLOW payments inside P2P PRIME settlement do not emit extra PRIME;
- there is no protocol sale of PRIME from reserve.

Launch posture:

- deployment parameters are aggressive Prime Rush mode, not conservative anti-loop mode;
- at current parameters, public emission starts at `0%` saturation, so `1 FLOW` transfer can mint about `0.001 PRIME`;
- at `maxClaimPerPrime = 5 FLOW`, that minted PRIME has a maximum release value of about `0.005 FLOW` while the transfer fee is `0.001 FLOW`;
- redemption is not a hard threshold gate in this version: PRIME payout is driven by the stronger of active-ratio stress and PRIME scarcity, then bounded by reserve pro-rata share and per-block budget;
- this is intentional bootstrap behavior, so loop farming can be economically attractive while PRIME is scarce and reserve liquidity exists;
- `PrimeToken` owner should be transferred to a multisig or timelock before a public live test.

Run tests:

```bash
forge test -vvv
```

Repository layout:

- `src/`: protocol contracts;
- `script/DeploySolidus.s.sol`: production/testnet deployment script;
- `script/testnet/`: smoke and live-test helper scripts;
- `test/`: Forge protocol tests;
- `docs/`: protocol docs and papers.

The tests cover:

- FLOW transfer fees going to reserve;
- FLOW circulation emitting PRIME;
- PRIME wallet-to-wallet transfer restriction;
- PRIME `approve` and `transferFrom` restrictions;
- user-to-user PRIME settlement paid in FLOW through `PrimeMarket`;
- current emission economics visibility for Prime Rush mode;
- redemption blocked only when both active-ratio stress and PRIME scarcity are zero;
- PRIME redemption releasing FLOW through reserve-backed, capped, per-block-throttled claims;
- slippage protection and per-block release budget;
- bounded saturation power;
- inactivity pressure moving FLOW into reserve.

Deployment parameter notes live in [docs/PARAMETERS.md](/home/azat/Projects/flow/docs/PARAMETERS.md).

Detailed monetary mechanics live in [docs/WHITEPAPER.md](/home/azat/Projects/flow/docs/WHITEPAPER.md).

## Frontend

Frontend app lives in `frontend/`.

Quick start:

```bash
cd frontend
cp .env.example .env.local
npm install
npm run dev
```

Then open `http://localhost:3000`.

## Legacy research

`research/` is legacy simulation work and is not part of the MVP package.
