#!/usr/bin/env bash
# Verifies Solidus implementation contracts on Base Sepolia.
# Basescan can then detect the ERC-1967 proxy/implementation relationship.
set -euo pipefail

source .env

CHAIN=84532

FLOW_IMPL=${FLOW_IMPL:?set FLOW_IMPL}
PRIME_IMPL=${PRIME_IMPL:?set PRIME_IMPL}
RESERVE_IMPL=${RESERVE_IMPL:?set RESERVE_IMPL}
MARKET_IMPL=${MARKET_IMPL:?set MARKET_IMPL}

verify() {
  local address=$1
  local contract=$2
  forge verify-contract \
    --chain "$CHAIN" \
    --etherscan-api-key "$BASESCAN_API_KEY" \
    "$address" \
    "$contract"
}

verify "$FLOW_IMPL" src/FlowToken.sol:FlowToken
verify "$PRIME_IMPL" src/PrimeToken.sol:PrimeToken
verify "$RESERVE_IMPL" src/Reserve.sol:Reserve
verify "$MARKET_IMPL" src/PrimeMarket.sol:PrimeMarket

echo "Verified implementations. Proxies should be detected as ERC-1967 proxies by Basescan."
