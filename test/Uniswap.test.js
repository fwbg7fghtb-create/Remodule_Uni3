const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-network-helpers");

describe("Uniswap Contracts", function () {
  let owner, addr1, addr2;
  let token0, token1;
  let v2Singleton, v4Pool;

  beforeEach(async function () {
    [owner, addr1, addr2] = await ethers.getSigners();

    // Deploy test tokens
    const ERC20 = await ethers.getContractFactory("contracts/test/ERC20.sol:ERC20");
    token0 = await ERC20.deploy(ethers.parseEther("10000"));
    token1 = await ERC20.deploy(ethers.parseEther("10000"));

    // Ensure token0 < token1
    if (token0.target > token1.target) {
      [token0, token1] = [token1, token0];
    }

    // Deploy V2 Singleton
    const V2Singleton = await ethers.getContractFactory("UniswapV2Singleton");
    v2Singleton = await V2Singleton.deploy();

    // Deploy V4 Style Pool
    const V4Pool = await ethers.getContractFactory("UniswapV4StylePool");
    v4Pool = await V4Pool.deploy();
  });

  describe("UniswapV2Singleton", function () {
    it("Should create a pool", async function () {
      const tx = await v2Singleton.createPool(token0.target, token1.target);
      await tx.wait();

      const poolId = await v2Singleton.getPoolId(token0.target, token1.target);
      const pool = await v2Singleton.pools(poolId);

      expect(pool.exists).to.equal(true);
      expect(pool.token0).to.equal(token0.target);
      expect(pool.token1).to.equal(token1.target);
    });

    it("Should not create duplicate pool", async function () {
      await v2Singleton.createPool(token0.target, token1.target);
      
      try {
        await v2Singleton.createPool(token0.target, token1.target);
        expect.fail("Should have reverted");
      } catch (error) {
        expect(error.message).to.include("POOL_EXISTS");
      }
    });

    it("Should get correct poolId", async function () {
      const poolId1 = await v2Singleton.getPoolId(token0.target, token1.target);
      const poolId2 = await v2Singleton.getPoolId(token1.target, token0.target);
      
      expect(poolId1).to.equal(poolId2);
    });
  });

  describe("UniswapV4StylePool", function () {
    it("Should create a pool with fee tier", async function () {
      const fee = 3000; // 0.3%
      const tx = await v4Pool.createPool(token0.target, token1.target, fee);
      await tx.wait();

      const poolId = await v4Pool.getPoolId(token0.target, token1.target, fee);
      const pool = await v4Pool.getPool(poolId);

      expect(pool[0]).to.equal(token0.target); // token0
      expect(pool[1]).to.equal(token1.target); // token1
      expect(Number(pool[2])).to.equal(fee); // fee
    });

    it("Should reject invalid fee tier", async function () {
      try {
        await v4Pool.createPool(token0.target, token1.target, 1000);
        expect.fail("Should have reverted");
      } catch (error) {
        expect(error.message).to.include("INVALID_FEE");
      }
    });

    it("Should support multiple fee tiers for same pair", async function () {
      await v4Pool.createPool(token0.target, token1.target, 500);
      await v4Pool.createPool(token0.target, token1.target, 3000);
      await v4Pool.createPool(token0.target, token1.target, 10000);

      const poolId1 = await v4Pool.getPoolId(token0.target, token1.target, 500);
      const poolId2 = await v4Pool.getPoolId(token0.target, token1.target, 3000);
      const poolId3 = await v4Pool.getPoolId(token0.target, token1.target, 10000);

      expect(poolId1).to.not.equal(poolId2);
      expect(poolId2).to.not.equal(poolId3);
    });
  });

  describe("Cross-Pool Reserves", function () {
    it("Should track global reserves", async function () {
      const fee = 3000;
      await v4Pool.createPool(token0.target, token1.target, fee);

      const reserve0 = await v4Pool.getReserve(token0.target);
      const reserve1 = await v4Pool.getReserve(token1.target);

      expect(Number(reserve0)).to.equal(0);
      expect(Number(reserve1)).to.equal(0);
    });
  });
});
