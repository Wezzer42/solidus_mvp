#!/usr/bin/env bash
# Verifies all Solidus contracts on Base Sepolia Basescan.
set -euo pipefail

source .env

CHAIN=84532

# Fill these from broadcast/DeploySolidus.s.sol/84532/run-latest.json after deployment.
FLOW=${FLOW_ADDRESS:?set FLOW_ADDRESS}
PRIME=${PRIME_ADDRESS:?set PRIME_ADDRESS}
RESERVE=${RESERVE_ADDRESS:?set RESERVE_ADDRESS}
MARKET=${MARKET_ADDRESS:?set MARKET_ADDRESS}

echo "==> Verifying FlowToken ($FLOW)"
forge verify-contract \
  --chain $CHAIN \
  --etherscan-api-key "$BASESCAN_API_KEY" \
  --constructor-args $(cast abi-encode "constructor(uint256,uint256,uint256,uint256)" \
    10000000000000000000000000000 10 2592000 100) \
  $FLOW \
  src/FlowToken.sol:FlowToken

echo "==> Verifying PrimeToken ($PRIME)"
forge verify-contract \
  --chain $CHAIN \
  --etherscan-api-key "$BASESCAN_API_KEY" \
  --constructor-args $(cast abi-encode "constructor(uint256)" \
    1200000000000000000000000000) \
  $PRIME \
  src/PrimeToken.sol:PrimeToken

echo "==> Verifying Reserve ($RESERVE)"
forge verify-contract \
  --chain $CHAIN \
  --etherscan-api-key "$BASESCAN_API_KEY" \
  --constructor-args $(cast abi-encode "constructor(address,address,uint256,uint256,uint256,uint256)" \
    $FLOW $PRIME 9000 4000 250 5000000000000000000) \
  $RESERVE \
  src/Reserve.sol:Reserve

echo "==> Verifying PrimeMarket ($MARKET)"
forge verify-contract \
  --chain $CHAIN \
  --etherscan-api-key "$BASESCAN_API_KEY" \
  --constructor-args $(cast abi-encode "constructor(address,address,address,uint256,uint256,uint256,uint256)" \
    $FLOW $PRIME $RESERVE 50 2000 4 240000000000000000000000000) \
  $MARKET \
  src/PrimeMarket.sol:PrimeMarket

echo ""
echo "==> Done. https://sepolia.basescan.org"
