# Solidus Monetary Protocol MVP

Solidity MVP for the Solidus FLOW / PRIME / RESERVE protocol on Base Sepolia.

The public testnet UI lives in a separate repository: **`solidus-frontend`** (sibling checkout at `/home/azat/Projects/solidus-frontend` or your GitHub org).

## Contracts

- `src/FlowToken.sol`: ERC-20 compatible FLOW with fixed supply, transfer fees, activity refresh, and inactivity pressure collection.
- `src/PrimeToken.sol`: non-transferable PRIME. Arbitrary `transfer`, `transferFrom`, and `approve` revert.
- `src/Reserve.sol`: holds FLOW reserve balances and releases FLOW through bounded PRIME redemption.
- `src/PrimeMarket.sol`: FLOW-settlement surface for user-to-user PRIME exchange and redemption routing.

## Core deployment parameters

Set in `script/DeploySolidus.s.sol`:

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

## Safety mechanics

- reserve redemption supports `minFlowOut`;
- reserve release budget is enforced per block;
- `saturationPower` is bounded to prevent transfer-path gas griefing;
- owner genesis PRIME is inside the cap, but does not compress public circulation rewards;
- user FLOW transfers directly to Reserve are forbidden;
- owner-only reserve seeding exists for launch/test liquidity and does not emit PRIME;
- P2P PRIME exchange burns seller PRIME and mints buyer PRIME through `PrimeMarket`;
- FLOW payments inside P2P PRIME settlement do not emit extra PRIME;
- there is no protocol sale of PRIME from reserve.

## Run tests

```bash
forge install foundry-rs/forge-std --no-commit
forge test -vvv
```

## Repository layout

- `src/`: protocol contracts
- `script/`: deployment and smoke scripts
- `test/`: Forge tests
- `docs/`: whitepaper, litepaper, parameters

## Docs

- [docs/PARAMETERS.md](docs/PARAMETERS.md)
- [docs/WHITEPAPER.md](docs/WHITEPAPER.md)
- [docs/LITEPAPER.md](docs/LITEPAPER.md)

## Legacy research

`research/` is legacy simulation work and is not part of this MVP repository.
