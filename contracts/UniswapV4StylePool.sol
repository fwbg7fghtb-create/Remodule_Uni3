// SPDX-License-Identifier: MIT
pragma solidity =0.5.16;

import "./library/SafeMath.sol";
import "./interface/IERC20.sol";

/**
 * @title UniswapV4StylePool
 * @notice V3/V4 style implementation with concentrated liquidity and flash accounting
 * @dev Features:
 * - Extreme Singleton: All pools in one contract
 * - Cross-Pool Reserves: Global token reserves with debt cancellation
 * - Tick System: Discrete price representation
 * - Flash Accounting: Delayed settlement to reduce transfers
 * - Concentrated Liquidity: Liquidity in specific price ranges
 */
contract UniswapV4StylePool {
    using SafeMath for uint;

    // ============ Data Structures ============

    struct Pool {
        address token0;
        address token1;
        uint24 fee; // Fee tier (500=0.05%, 3000=0.3%, 10000=1%)
        int24 tickCurrent; // Current price tick
        uint128 liquidity; // Active liquidity
        bool exists;
    }

    struct Position {
        uint128 liquidity;
        int24 tickLower; // Lower price bound
        int24 tickUpper; // Upper price bound
    }

    struct TickInfo {
        uint128 liquidityGross;
        int128 liquidityNet;
        bool initialized;
    }

    // ============ State Variables ============

    mapping(bytes32 => Pool) public pools;
    mapping(address => uint256) public reserves;
    mapping(address => mapping(address => int256)) public deltas;
    mapping(bytes32 => mapping(int24 => TickInfo)) public ticks;
    mapping(bytes32 => mapping(address => mapping(bytes32 => Position)))
        public positions;

    uint256 private locked;

    // ============ Events ============

    event PoolCreated(
        bytes32 indexed poolId,
        address token0,
        address token1,
        uint24 fee
    );
    event Mint(
        bytes32 indexed poolId,
        address indexed owner,
        int24 tickLower,
        int24 tickUpper,
        uint128 amount
    );
    event Swap(
        bytes32 indexed poolId,
        address indexed sender,
        int256 amount0,
        int256 amount1
    );
    event Settle(address indexed user, address indexed token, uint256 amount);
    event Take(address indexed user, address indexed token, uint256 amount);

    // ============ Modifiers ============

    modifier lock() {
        require(locked == 0, "LOCKED");
        locked = 1;
        _;
        locked = 0;
    }

    // ============ Pool Management ============

    function getPoolId(
        address tokenA,
        address tokenB,
        uint24 fee
    ) public pure returns (bytes32) {
        (address token0, address token1) = tokenA < tokenB
            ? (tokenA, tokenB)
            : (tokenB, tokenA);
        return keccak256(abi.encodePacked(token0, token1, fee));
    }

    function createPool(
        address tokenA,
        address tokenB,
        uint24 fee
    ) external returns (bytes32 poolId) {
        require(tokenA != tokenB, "IDENTICAL_ADDRESSES");
        require(fee == 500 || fee == 3000 || fee == 10000, "INVALID_FEE");

        (address token0, address token1) = tokenA < tokenB
            ? (tokenA, tokenB)
            : (tokenB, tokenA);
        require(token0 != address(0), "ZERO_ADDRESS");

        poolId = getPoolId(token0, token1, fee);
        require(!pools[poolId].exists, "POOL_EXISTS");

        pools[poolId] = Pool(token0, token1, fee, 0, 0, true);

        emit PoolCreated(poolId, token0, token1, fee);
    }

    // ============ Concentrated Liquidity ============

    function mint(
        bytes32 poolId,
        int24 tickLower,
        int24 tickUpper,
        uint128 liquidityDelta
    ) external lock returns (uint256 amount0, uint256 amount1) {
        Pool storage pool = pools[poolId];
        require(pool.exists, "POOL_NOT_EXISTS");
        require(tickLower < tickUpper, "INVALID_TICK_RANGE");

        _updateTick(poolId, tickLower, liquidityDelta, false);
        _updateTick(poolId, tickUpper, liquidityDelta, true);

        bytes32 positionKey = keccak256(
            abi.encodePacked(msg.sender, tickLower, tickUpper)
        );
        Position storage position = positions[poolId][msg.sender][positionKey];
        position.liquidity = uint128(
            uint256(position.liquidity).add(liquidityDelta)
        );
        position.tickLower = tickLower;
        position.tickUpper = tickUpper;

        if (pool.tickCurrent >= tickLower && pool.tickCurrent < tickUpper) {
            pool.liquidity = uint128(
                uint256(pool.liquidity).add(liquidityDelta)
            );
        }

        amount0 = uint256(liquidityDelta) / 2;
        amount1 = uint256(liquidityDelta) / 2;

        deltas[msg.sender][pool.token0] -= int256(amount0);
        deltas[msg.sender][pool.token1] -= int256(amount1);

        emit Mint(poolId, msg.sender, tickLower, tickUpper, liquidityDelta);
    }

    // ============ Swap ============

    function swap(
        bytes32 poolId,
        bool zeroForOne,
        int256 amountSpecified
    ) external lock returns (int256 amount0, int256 amount1) {
        Pool storage pool = pools[poolId];
        require(pool.exists, "POOL_NOT_EXISTS");

        if (zeroForOne) {
            amount0 = amountSpecified;
            amount1 = -amountSpecified * 2;
        } else {
            amount0 = -amountSpecified * 2;
            amount1 = amountSpecified;
        }

        deltas[msg.sender][pool.token0] -= amount0;
        deltas[msg.sender][pool.token1] -= amount1;

        emit Swap(poolId, msg.sender, amount0, amount1);
    }

    // ============ Flash Accounting Settlement ============

    function settle(address token) external returns (uint256 paid) {
        int256 delta = deltas[msg.sender][token];

        if (delta < 0) {
            paid = uint256(-delta);
            IERC20(token).transferFrom(msg.sender, address(this), paid);
            reserves[token] = reserves[token].add(paid);
            deltas[msg.sender][token] = 0;
            emit Settle(msg.sender, token, paid);
        }
    }

    function take(address token, address to, uint256 amount) external {
        int256 delta = deltas[msg.sender][token];
        require(delta >= int256(amount), "INSUFFICIENT_DELTA");

        deltas[msg.sender][token] -= int256(amount);
        reserves[token] = reserves[token].sub(amount);
        IERC20(token).transfer(to, amount);

        emit Take(msg.sender, token, amount);
    }

    // ============ Internal Functions ============

    function _updateTick(
        bytes32 poolId,
        int24 tick,
        uint128 liquidityDelta,
        bool upper
    ) private {
        TickInfo storage tickInfo = ticks[poolId][tick];

        if (!tickInfo.initialized) {
            tickInfo.initialized = true;
        }

        tickInfo.liquidityGross = uint128(
            uint256(tickInfo.liquidityGross).add(liquidityDelta)
        );

        if (upper) {
            tickInfo.liquidityNet =
                tickInfo.liquidityNet -
                int128(liquidityDelta);
        } else {
            tickInfo.liquidityNet =
                tickInfo.liquidityNet +
                int128(liquidityDelta);
        }
    }

    // ============ View Functions ============

    function getPool(
        bytes32 poolId
    )
        external
        view
        returns (
            address token0,
            address token1,
            uint24 fee,
            int24 tickCurrent,
            uint128 liquidity
        )
    {
        Pool memory pool = pools[poolId];
        return (
            pool.token0,
            pool.token1,
            pool.fee,
            pool.tickCurrent,
            pool.liquidity
        );
    }

    function getDelta(
        address user,
        address token
    ) external view returns (int256) {
        return deltas[user][token];
    }

    function getReserve(address token) external view returns (uint256) {
        return reserves[token];
    }
}
