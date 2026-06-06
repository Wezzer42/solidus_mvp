# Solidus Protocol Whitepaper

```text
Solidus

Mine the economy, not the hardware.

FLOW is used.
PRIME is earned.

Public testnet: Base Sepolia (see Live Deployment).
Short overview: docs/LITEPAPER.md
```

Version: MVP live-test draft (Base Sepolia v3)

The service-wallet and multisig mechanics described in this draft are
implemented and tested in the current source tree but require the next
upgradeable testnet rollout. The listed Base Sepolia v3 contracts are legacy
direct deploys that predate the proxy architecture.

**Pre-audit:** the protocol is **fully upgradeable** — logic and monetary
parameters can change in place through an authorized upgrade path. Contract
addresses stay stable across upgrades.

**Post-audit:** the same deployment **transitions to immutable** — upgrades,
parameters, service-wallet registration, and additional reserve seeding are
frozen. Emergency pause/unpause and ownership remain under multisig.

## Abstract

Solidus is a dual-layer monetary protocol with separate FLOW circulation and PRIME reserve-power mechanics.

The protocol separates two monetary functions:

- FLOW is the liquid settlement layer.
- PRIME is the reserve-power layer.

For a non-technical overview, see [LITEPAPER.md](./LITEPAPER.md).

## Economic Cycle

```mermaid
flowchart TD
  FLOW[FLOW in circulation]
  ACT[Transfers and fees]
  PRIME[PRIME earned]
  RP[Reserve power]
  RED[Redemption]
  FLOW --> ACT
  ACT --> PRIME
  PRIME --> RP
  RP --> RED
  RED --> FLOW
```

In plain terms:

```text
FLOW
 ↓ activity (transfers)
PRIME
 ↓ reserve power
redemption
 ↓
FLOW
```

Fees and inactivity pressure move FLOW into the Reserve. PRIME emission scales with total supply relative to cap. Redemption burns PRIME and reduces total supply.

## System Components

The Solidity MVP contains four contracts:

- `FlowToken.sol`
- `PrimeToken.sol`
- `Reserve.sol`
- `PrimeMarket.sol`

These contracts implement three monetary states:

- active FLOW in free circulation;
- reserve FLOW held by the protocol Reserve;
- PRIME supply representing reserve-power generated from FLOW circulation.

## FLOW

FLOW is the liquid currency layer.

FLOW properties:

- ERC-20 compatible;
- fixed total supply;
- freely transferable;
- used for settlement and movement;
- standard user transfers pay a small protocol transfer fee;
- any nonzero outgoing user transfer refreshes the sender's activity state.

### FLOW Supply Invariant

FLOW total supply is fixed:

```text
FLOW_total = FLOW_active + FLOW_reserve
```

No FLOW is destroyed. No new FLOW is inflationarily minted. FLOW only changes location:

```text
active FLOW -> reserve FLOW
reserve FLOW -> active FLOW
```

## Reserve FLOW

The Reserve is a protocol-controlled contract that holds FLOW.

The Reserve accumulates FLOW from:

- FLOW transfer fees;
- inactivity pressure;
- owner-only launch/test seeding through `seedReserve`.

User transfers directly into the Reserve are forbidden.

The Reserve can release FLOW only through PRIME redemption.

### Reserve Account Rules

Reserve is a protocol state, not a normal economic wallet:

- inactivity pressure never applies to Reserve;
- users cannot transfer FLOW directly into Reserve;
- Reserve receives FLOW only from transfer fees, inactivity pressure, and owner-only launch seeding;
- Reserve releases FLOW only through PRIME redemption;
- Reserve release pays no FLOW fee and emits no PRIME;
- Reserve cannot receive, mint, or burn PRIME on its own account;
- Reserve owner has no arbitrary FLOW withdrawal function;
- every release is bounded by the remaining per-block release budget.

## PRIME

PRIME is the reserve-power layer.

PRIME properties:

- minted only through FLOW circulation or protocol-defined genesis allocation;
- non-transferable wallet-to-wallet;
- cannot be approved through standard ERC-20 allowance;
- cannot be freely placed into PRIME/ETH or PRIME/USDT pools;
- can move only through FLOW settlement in `PrimeMarket`;
- can be burned through Reserve redemption.

The core law is:

```text
PRIME can only move through FLOW.
```

A user cannot send PRIME directly to another wallet. To transfer PRIME exposure, a seller places a PRIME sell order in `PrimeMarket`, a buyer pays FLOW, seller PRIME is burned, and the buyer receives newly minted PRIME in the same amount.

## Genesis Allocation

The MVP deployment mints:

```text
PRIME cap = 1,200,000,000 PRIME
founder allocation = 240,000,000 PRIME
founder allocation = 20% of cap
```

Founder PRIME is inside total PRIME supply and therefore affects total scarcity and market supply.

Founder PRIME is included in emission saturation:

```text
emission_supply = PRIME_total_supply
emission_cap = PRIME_cap
```

Therefore circulation rewards start at:

```text
emission saturation = 20%
```

## FLOW Transfer Fee

Every standard user FLOW transfer pays a protocol fee.

MVP deployment:

```text
FLOW transfer fee = 0.10%
```

The fee moves to Reserve:

```text
sender FLOW -> recipient FLOW
fee FLOW -> Reserve
```

On each transfer, the fee is deducted from the sender and credited to the Reserve before the net amount is delivered to the recipient.

Zero-value transfers are rejected. Very small nonzero transfers remain valid
even when the calculated FLOW fee rounds to zero; they still require an
on-chain transaction and gas.

Activity is sender-only participation:

```text
nonzero outgoing user transfer -> sender activity refreshed
incoming FLOW                  -> no refresh
```

Faucet distributions, service-wallet transfers, Reserve releases, and owner
reserve seeding do not refresh activity.

The first FLOW receipt by a wallet starts its inactivity period without marking
the wallet as active. Later incoming transfers do not extend that period. This
prevents newly funded wallets from being penalized immediately while preserving
the rule that receiving is not participation.

## Faucet Service Wallet

The public testnet faucet is a permanently restricted service wallet. It exists
only to distribute a predefined amount of test FLOW without changing the
economic measurements of normal circulation.

The owner multisig funds and locks the faucet atomically:

```text
fundServiceWallet(faucet, amount)
```

After registration:

- the faucet can only send FLOW out;
- all incoming FLOW transfers to the faucet revert;
- outgoing faucet distributions pay no FLOW transfer fee;
- outgoing faucet distributions emit no PRIME;
- inactivity pressure cannot be collected from the faucet;
- PRIME cannot be minted to or burned from the faucet, including by protocol operators;
- the faucet cannot buy, sell, or redeem PRIME;
- service-wallet status cannot be removed, including by the owner multisig.

The faucet must hold zero PRIME before registration. Its FLOW balance is fixed
at registration and can only decrease through outgoing distributions.

## PRIME Emission

PRIME is emitted from standard FLOW circulation.

On every non-service FLOW transfer, the sender receives a PRIME emission quote
based on eligible FLOW volume and total PRIME saturation. Faucet distributions
do not emit PRIME.

Deployment parameters:

```text
circulationRewardBps = 2000   // 20% of FLOW volume is eligible
baseEmissionBps      = 50     // 0.50% of eligible volume
saturationPower      = 1
```

Raw emission:

```text
eligible_volume = FLOW_volume * 20%
raw_PRIME = eligible_volume * 0.50%
```

Before any PRIME exists:

```text
1 FLOW transferred -> 0.001 PRIME
```

### Public Saturation Curve

Emission saturation includes all outstanding PRIME:

```text
fill =
PRIME_total_supply / PRIME_cap
```

Remaining public capacity:

```text
remaining = 1 - fill
```

Emission multiplier:

```text
saturation_multiplier = remaining
```

Final emission:

```text
PRIME_minted =
raw_PRIME * saturation_multiplier
```

At launch, founder allocation fills 20% of cap:

```text
launch emission multiplier = 1 - 20% = 80%
```

## Reserve Redemption

PRIME can release FLOW from Reserve.

Redemption burns PRIME:

```text
PRIME burned -> FLOW released from Reserve
```

The redemption value is bounded by three layers:

- per-PRIME signal;
- pro-rata reserve backing;
- per-block release budget.

## Per-PRIME Signal

The Reserve uses two linear signals:

- active-ratio stress;
- PRIME scarcity.

The stronger signal wins:

```text
signal = max(active_ratio_stress, prime_scarcity)
```

Redemption signal:

```text
redemption_signal =
max(active_ratio_stress, prime_scarcity)
```

## Active-Ratio Stress

Active FLOW ratio:

```text
active_ratio = FLOW_active / FLOW_total
```

Deployment:

```text
maxRedeemActiveRatio = 90%
minRedeemActiveRatio = 40%
```

Stress function:

```text
if active_ratio >= 90%:
    active_ratio_stress = 0

if active_ratio <= 40%:
    active_ratio_stress = 1

else:
    active_ratio_stress =
        (90% - active_ratio) / (90% - 40%)
```

Redemption payout scales linearly between `minRedeemActiveRatio` and `maxRedeemActiveRatio`.

## PRIME Scarcity

PRIME scarcity uses total outstanding PRIME supply, including founder PRIME:

```text
prime_scarcity =
1 - PRIME_total_supply / PRIME_cap
```

At genesis:

```text
PRIME_total_supply = 20% of cap
prime_scarcity = 80%
```

Therefore the scarcity signal at genesis is `80%`.

## Pro-Rata Reserve Backing

PRIME redemption starts from the pro-rata backing of a PRIME amount:

```text
pro_rata_claim =
Reserve_FLOW * PRIME_amount / PRIME_total_supply
```

Budget-free redemption floor:

```text
redeem_floor =
pro_rata_claim * redemption_signal
```

This floor is used by `PrimeMarket` to prevent PRIME sell orders below current redemption value.

## Per-Block Release Budget

Actual redemption is throttled by a block budget.

Deployment:

```text
maxReleaseBps = 250
max release per block = 2.50% of Reserve
```

Actual quote:

```text
quoteRedeem =
min(redeem_floor, remaining_block_budget)
```

If the requested PRIME amount exceeds the remaining block budget, the protocol burns only the proportional PRIME amount required for the actual FLOW release. Excess PRIME remains with the holder.

## Launch Reserve Seeding

The deployment script seeds 50% of FLOW supply into the Reserve:

```text
FLOW supply = 10,000,000,000
initial Reserve = 5,000,000,000 FLOW
initial active FLOW = 5,000,000,000 FLOW
initial active ratio = 50%
```

This is done through owner-only `seedReserve`.

The seed:

- does not emit PRIME;
- is not a user interaction path;
- moves FLOW from the owner balance into the Reserve.

At launch, active-ratio stress and scarcity are both approximately 80%:

```text
active_ratio = 50%
active_ratio_stress = (90 - 50) / (90 - 40) = 80%
prime_scarcity = 80%
redemption_signal = 80%
```

Therefore launch redemption power is approximately:

```text
pro-rata reserve share * 80%
```

subject to pro-rata reserve backing and per-block budget.

## PrimeMarket

PrimeMarket provides FLOW-settled PRIME exchange.

Seller flow:

```text
seller places PRIME sell order
buyer pays FLOW
seller PRIME is burned
buyer PRIME is minted
```

This preserves the rule:

```text
PRIME only moves through FLOW.
```

FLOW payments inside `buyPrimeFromUser` do not emit extra PRIME.

PrimeMarket is limited to:

```text
PRIME <-> FLOW
```

It is not a generic token exchange. PRIME cannot be listed directly against ETH, USDC, USDT, or arbitrary ERC-20 tokens.

The market exposes its order list on-chain:

```text
nextOrderId
orders[id]
activeOrderIdOf[seller]
```

This avoids an off-chain database for PRIME order discovery. The backend does not need to index seller addresses to show the current PRIME/FLOW order list.

## Sell Order Floor

A seller cannot place a PRIME order below redemption floor:

```text
flowPrice >= reserve.quoteRedeemFloor(primeAmount)
```

The floor is re-validated when a buyer executes the order.

## Inactivity Pressure

Holding inactive FLOW for long periods creates reserve pressure.

Deployment:

```text
inactivity period = 30 days
inactivity pressure = 1%
```

If an account is inactive for the period, anyone can call:

```text
collectInactivityPressure(account)
```

The collected FLOW goes **only to Reserve**. The caller receives no share, fee,
or reward. The function is a permissionless public trigger; proceeds are not
distributed to participants who invoke it.

Mechanics per call:

```text
inactive_account FLOW  ->  Reserve
caller                 ->  receives 0 FLOW
```

At most one successful collection per inactive account per block
(`lastPressureBlock` guard).

Excluded from collection:

- Reserve itself (`ReserveProtected`);
- registered service wallets such as the testnet faucet (`ServiceWalletProtected`);
- accounts still inside the inactivity period;
- accounts with zero computed pressure amount.

Any nonzero outgoing standard user transfer refreshes the sender's activity
state. Receiving FLOW is not participation and never refreshes the recipient.

For inactivity accounting, the first FLOW receipt starts a wallet's initial
inactivity period. Additional incoming transfers do not reset it.

After a successful inactivity collection, the protocol starts a new inactivity
period for the charged account. This prevents repeated pressure collection every
block; it is accounting state, not user participation.

## Monetary Cycle

```text
FLOW circulates
-> transfer fees enter Reserve
-> inactive FLOW enters Reserve
-> FLOW circulation emits PRIME
-> PRIME emission scales with total supply / cap
-> PRIME redeems Reserve FLOW
-> redemption burns PRIME
-> burned PRIME reduces total supply
-> FLOW returns to active circulation
```

## Per-Block Release Budget And Redemption Ordering

Reserve release within a block is capped by `maxReleaseBps`. Multiple redeemers in the same block share one budget counter.

The first redemption in a block consumes budget until it is exhausted. Later redemptions in the same block receive zero FLOW if the budget is already spent.

Pro-rata claim size scales with the redeemer's PRIME balance relative to total PRIME supply. Larger PRIME balances correspond to larger pro-rata shares of the Reserve.

## Security Properties

Current protections include:

- PRIME direct transfer disabled;
- PRIME approval disabled;
- permanently restricted faucet service wallet;
- incoming FLOW to the faucet disabled;
- faucet fee, inactivity, PRIME mint, PRIME burn, market, and redemption paths disabled;
- FLOW direct transfer to Reserve disabled;
- PrimeMarket floor check;
- PrimeMarket settlement re-validation;
- no PRIME emission during P2P settlement FLOW payment;
- saturation power bounded;
- Reserve release budget per block;
- redemption slippage protection;
- same-block inactivity drain loop guard;
- two-step ownership transfer.

## Upgrade Lifecycle

Solidus has two explicit deployment phases.

### Phase A — Pre-audit (fully upgradeable)

Before an external security audit, the protocol is **not immutable**.

Core contracts (`FlowToken`, `PrimeToken`, `Reserve`, `PrimeMarket`) are
deployed behind upgradeable proxies. The owner multisig can authorize
implementation upgrades.

Through upgrades, the protocol may change:

- contract logic (fees, emission, redemption, guards, service-wallet rules);
- monetary parameters (ratio thresholds, release caps, emission constants);
- internal wiring between protocol contracts.

User-facing **proxy addresses do not change** when logic is upgraded. Frontend
and integrations bind to stable proxy addresses.

```text
pre-audit state:
  proxy addresses (stable for users)
  -> implementation vN (replaceable by owner multisig)
  -> parameters mutable through upgraded logic
```

### Phase B — Post-audit (immutable)

After a completed external audit of a chosen implementation set, the protocol
**transitions to immutable**:

```text
post-audit state:
  audited implementation pinned
  upgrade path disabled (renounced or permanently blocked)
  monetary parameters frozen
  multisig retains admin for non-upgrade operations only
```

Immutability means:

- no further implementation upgrades on the audited deployment;
- no parameter changes that would alter monetary rules;
- no new service wallets and no additional owner reserve seeding;
- FLOW supply invariant and PRIME cap remain fixed on that deployment.

A future breaking change would require a **new audited deployment**, not an
upgrade of the frozen one.

### Emergency pause (kill switch)

The owner multisig can halt protocol operations without redeploying or changing
proxy addresses.

`pauseProtocol()` / `unpauseProtocol()` exist on each core contract
(`FlowToken`, `PrimeToken`, `Reserve`, `PrimeMarket`). A full stop requires
pausing **all four** proxies. The owner Safe should execute pause, freeze, and
upgrade operations as atomic four-contract batches to avoid partial protocol
states.

While paused:

- FLOW transfers, fees, inactivity pressure, and reserve releases are blocked;
- PRIME mint/burn through protocol operators is blocked;
- new PrimeMarket orders, P2P settlement, and redemption entrypoints are blocked;
- existing PrimeMarket orders can still be cancelled;
- owner reserve seeding and service-wallet funding are blocked;
- view functions and owner admin (including pause/unpause itself) remain available.

Pause is independent of `freezeProtocol()`: it works both pre-audit and
post-audit as a reversible circuit breaker.

### Governance expectations

| Phase | Upgradeable | Parameters | Addresses | Emergency pause |
|-------|-------------|------------|-----------|-----------------|
| Pre-audit | yes | mutable | stable proxies | yes |
| Post-audit | no | frozen | same proxies, frozen logic | yes |

### Testnet note

Listed Base Sepolia v3 addresses predate the upgradeable proxy architecture and
are legacy direct deployments. The next testnet rollout targets Phase A
(fully upgradeable proxies). Phase B begins only after audit and an explicit
immutability transition on the chosen deployment.

## Non-Goals

Solidus MVP does not attempt to solve:

- perfect bot detection;
- KYC;
- governance;
- oracle-based price stabilization;
- stablecoin parity;
- universal fairness across all participants;
- prevention of all speculative behavior.

## Live Deployment (Base Sepolia)

v3 — enumerable PRIME/FLOW market, dual-signal redemption, 50% reserve pre-seed.

| Contract | Address | Explorer |
|----------|---------|----------|
| FlowToken | `0xBC9c05E0397Ab2C52F08a3F86a13541AC5045F60` | [Basescan](https://sepolia.basescan.org/address/0xbc9c05e0397ab2c52f08a3f86a13541ac5045f60#code) |
| PrimeToken | `0x90a0535cB8Fbe144E4b975E4ba8570760074d374` | [Basescan](https://sepolia.basescan.org/address/0x90a0535cb8fbe144e4b975e4ba8570760074d374#code) |
| Reserve | `0x7501418DbBC6fBB8a7f60BACd07b02C13786bE66` | [Basescan](https://sepolia.basescan.org/address/0x7501418dbbc6fbb8a7f60bacd07b02c13786be66#code) |
| PrimeMarket | `0xBFcA4aBD77c90E355C6e257cb619F5562c4FeD3f` | [Basescan](https://sepolia.basescan.org/address/0xbfca4abd77c90e355c6e257cb619f5562c4fed3f#code) |

Chain ID: `84532` (Base Sepolia).

Public UI: separate **`solidus-frontend`** repository. Configure the four contract addresses above in frontend `.env.local`.

### Deprecated testnet deployments

Do not use these addresses after the v3 redeploy:

| Version | FlowToken | PrimeToken | Reserve | PrimeMarket |
|---------|-----------|------------|---------|-------------|
| v2 | `0xa0279255A3465A1e050492a06eCB23Ee77Fa3877` | `0xD3fe2b908A19a66C03d0d7E64E6A46CA909770D5` | `0xd4f50053150364e0913c7caB0b12f96864C574d1` | `0xE37302f26b2a908B3d64D4cEe5D26E815c1d484f` |
| v1 | `0x136F24F4dBE9E14960104307Dc11AAab85B4B5C7` | `0xfe27ff725e47ABDa0D2c35c3cbB9538700f6C9f8` | `0xAC86181E356c326467140F2309eeae6c8fA84C03` | — |

## Deployment Parameters

MVP deployment constants:

```text
FLOW supply              = 10,000,000,000 FLOW
initial Reserve seed     = 5,000,000,000 FLOW
PRIME cap                = 1,200,000,000 PRIME
founder PRIME            = 240,000,000 PRIME
FLOW transfer fee        = 0.10%
inactivity period        = 30 days
inactivity pressure      = 1.00%
baseEmissionBps          = 50
circulationRewardBps     = 2000
saturationPower          = 1
maxClaimPerPrime         = deprecated compatibility field
maxReleaseBps            = 250
maxRedeemActiveRatioBps  = 9000
minRedeemActiveRatioBps  = 4000
```
