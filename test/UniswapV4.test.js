const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("Uniswap V4 Style Pool", function () {
  let owner, addr1;
  let token0, token1;
  let v4Pool;

  beforeEach(async function () {
    [owner, addr1] = await ethers.getSigners();

    // Deploy test tokens
    const ERC20 = await ethers.getContractFactory("contracts/test/ERC20.sol:ERC20");
    token0 = await ERC20.deploy(ethers.parseEther("10000"));
    token1 = await ERC20.deploy(ethers.parseEther("10000"));

    // Ensure token0 < token1
    if (token0.target > token1.target) {
      [token0, token1] = [token1, token0];
    }

    // Deploy V4 Style Pool
    const V4Pool = await ethers.getContractFactory("UniswapV4StylePool");
    v4Pool = await V4Pool.deploy();
  });

  describe("Pool Creation", function () {
    it("Should create a pool with fee tier", async function () {
      const fee = 3000;
      await v4Pool.createPool(token0.target, token1.target, fee);

      const poolId = await v4Pool.getPoolId(token0.target, token1.target, fee);
      const pool = await v4Pool.getPool(poolId);

      expect(pool[0]).to.equal(token0.target);
      expect(pool[1]).to.equal(token1.target);
      expect(Number(pool[2])).to.equal(fee);
    });

    it("Should reject invalid fee tier", async function () {
      try {
        await v4Pool.createPool(token0.target, token1.target, 1000);
        expect.fail("Should have reverted");
      } catch (error) {
        expect(error.message).to.include("INVALID_FEE");
      }
    });

    it("Should support multiple fee tiers", async function () {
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
      await v4Pool.createPool(token0.target, token1.target, 3000);

      const reserve0 = await v4Pool.getReserve(token0.target);
      const reserve1 = await v4Pool.getReserve(token1.target);

      expect(Number(reserve0)).to.equal(0);
      expect(Number(reserve1)).to.equal(0);
    });
  });

  describe("PoolId Generation", function () {
    it("Should generate consistent poolId", async function () {
      const poolId1 = await v4Pool.getPoolId(token0.target, token1.target, 3000);
      const poolId2 = await v4Pool.getPoolId(token1.target, token0.target, 3000);

      expect(poolId1).to.equal(poolId2);
    });

    it("Should generate different poolIds for different fees", async function () {
      const poolId1 = await v4Pool.getPoolId(token0.target, token1.target, 500);
      const poolId2 = await v4Pool.getPoolId(token0.target, token1.target, 3000);

      expect(poolId1).to.not.equal(poolId2);
    });
  });
});
