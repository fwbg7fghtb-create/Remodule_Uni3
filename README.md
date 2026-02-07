# Uniswap V2 Improved

An improved implementation of Uniswap V2 incorporating architectural patterns from V3 and V4.

## What's Different

This project takes the core AMM logic from Uniswap V2 and rebuilds it with modern patterns:

- **Singleton Architecture**: All trading pairs live in one contract instead of deploying a new contract for each pair
- **Cross-Pool Reserves**: Tokens are stored globally, allowing debt cancellation across different pools
- **Tick-Based Pricing**: Prices are represented as discrete ticks (like V3) for better precision and gas efficiency
- **Flash Accounting**: Transactions only record debts during execution and settle at the end, reducing token transfers

## Contracts

### UniswapV4StylePool.sol
The main contract implementing all the improvements. Supports:
- Multiple fee tiers (0.05%, 0.3%, 1%)
- Concentrated liquidity positions
- Global token reserves
- Delayed settlement system

### UniswapV2Singleton.sol
A simpler version that keeps V2's constant product formula but uses the singleton pattern.

## Getting Started

```bash
npm install
npx hardhat compile
npx hardhat test
```

## Why This Matters

Traditional V2 deploys a new contract for every trading pair. If you want ETH/USDC, that's one contract. ETH/DAI? Another contract. This gets expensive and makes certain optimizations impossible.

By putting everything in one contract, we can:
- Save gas on deployment
- Share liquidity more efficiently
- Cancel out intermediate tokens in multi-hop swaps
- Support multiple fee tiers for the same pair

## Example

```solidity
// Create a pool with 0.3% fee
bytes32 poolId = pool.createPool(tokenA, tokenB, 3000);

// Add liquidity in a specific price range
pool.mint(poolId, tickLower, tickUpper, amount);

// Swap tokens
pool.swap(poolId, true, amountIn);

// Settle your debts
pool.settle(tokenA);
pool.take(tokenB, recipient, amountOut);
```

## Testing

Run the test suite:
```bash
npx hardhat test test/UniswapV4.test.js
```

Current test coverage includes pool creation, fee validation, and reserve tracking.

## Notes

This is an experimental implementation exploring different architectural approaches to AMMs. The math is simplified in some places - a production version would need proper price calculations and additional safety checks.

## License

MIT
