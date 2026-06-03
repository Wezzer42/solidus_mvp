# Solidus Monetary Protocol MVP

Solidity MVP for the Solidus FLOW / PRIME / RESERVE protocol on Base Sepolia.

Protocol repo: [github.com/Wezzer42/solidus_mvp](https://github.com/Wezzer42/solidus_mvp)

Public testnet UI lives in a separate **`solidus-frontend`** repository (not in this repo).

## Live deployment (Base Sepolia, v3)

Current testnet deployment: enumerable `PrimeMarket`, dual-signal redemption, 50% FLOW reserve pre-seed (`seedReserve`).

| Contract | Address | Explorer |
|----------|---------|----------|
| FlowToken | `0xBC9c05E0397Ab2C52F08a3F86a13541AC5045F60` | [Basescan](https://sepolia.basescan.org/address/0xbc9c05e0397ab2c52f08a3f86a13541ac5045f60#code) |
| PrimeToken | `0x90a0535cB8Fbe144E4b975E4ba8570760074d374` | [Basescan](https://sepolia.basescan.org/address/0x90a0535cb8fbe144e4b975e4ba8570760074d374#code) |
| Reserve | `0x7501418DbBC6fBB8a7f60BACd07b02C13786bE66` | [Basescan](https://sepolia.basescan.org/address/0x7501418dbbc6fbb8a7f60bacd07b02c13786be66#code) |
| PrimeMarket | `0xBFcA4aBD77c90E355C6e257cb619F5562c4FeD3f` | [Basescan](https://sepolia.basescan.org/address/0xbfca4abd77c90e355c6e257cb619f5562c4fed3f#code) |

Chain ID: `84532`. Older v1/v2 deployments are deprecated — see [docs/WHITEPAPER.md](docs/WHITEPAPER.md#live-deployment-base-sepolia).

## Contracts

- `src/FlowToken.sol`: ERC-20 compatible FLOW with fixed supply, transfer fees, activity refresh, and inactivity pressure collection.
- `src/PrimeToken.sol`: non-transferable PRIME. Arbitrary `transfer`, `transferFrom`, and `approve` revert.
- `src/Reserve.sol`: holds FLOW reserve balances and releases FLOW through bounded PRIME redemption.
- `src/PrimeMarket.sol`: FLOW-settlement surface for user-to-user PRIME exchange and redemption routing.
- `src/testnet/TestExchange.sol`: testnet-only FLOW exchange for arbitrary owner-listed test ERC-20 assets. PRIME is explicitly forbidden as an exchange asset.
- `src/testnet/TestToken.sol`: mintable test ERC-20 used for testnet exchange liquidity examples.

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

## Testnet exchange

`TestExchange` is separate from `PrimeMarket`.

- `PrimeMarket`: only FLOW-settled PRIME movement.
- `TestExchange`: FLOW against arbitrary test ERC-20 currencies.

The exchange owner can list any test ERC-20 with fixed rates, except:

- FLOW itself;
- PRIME;
- zero address.

This keeps PRIME out of generic token exchange routes while still letting public testers trade FLOW against test currencies.

### Live test exchange (Base Sepolia)

| Contract | Address | Explorer |
|----------|---------|----------|
| TestExchange | `0xe7D2bd8519dA6Ef270a2fF03A3b491796bBd27aE` | [Basescan](https://sepolia.basescan.org/address/0xe7d2bd8519da6ef270a2ff03a3b491796bbd27ae#code) |
| tUSD | `0xADfD79E6ceb075BC069499Cf89D6dEAA72576783` | [Basescan](https://sepolia.basescan.org/address/0xadfd79e6ceb075bc069499cf89d6deaa72576783#code) |
| tBTC | `0xCe9ee185Bc4425497c757bbD621f305b7A93172a` | [Basescan](https://sepolia.basescan.org/address/0xce9ee185bc4425497c757bbd621f305b7a93172a#code) |

Initial liquidity:

- `499,500,000 FLOW` in `TestExchange` after FLOW transfer fee;
- `500,000,000 tUSD`;
- `500,000,000 tBTC`.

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
