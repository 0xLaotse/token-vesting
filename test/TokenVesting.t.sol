// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {TokenVesting} from "../src/TokenVesting.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract MockERC20 is ERC20 {
    constructor() ERC20("Mock", "MOCK") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract TokenVestingTest is Test {
    MockERC20 internal token;
    TokenVesting internal vesting;

    address internal owner = makeAddr("owner");
    address internal beneficiary = makeAddr("beneficiary");

    uint64 internal constant START = 1_700_000_000;
    uint64 internal constant CLIFF = 30 days;
    uint64 internal constant DURATION = 365 days;
    uint256 internal constant TOTAL = 1_000 ether;

    function setUp() public {
        vm.warp(START);
        token = new MockERC20();
        vesting = new TokenVesting(IERC20(address(token)), beneficiary, START, CLIFF, DURATION, true, owner);
        token.mint(address(vesting), TOTAL);
    }

    // --- vesting schedule ---

    function test_NothingVestedBeforeCliff() public {
        vm.warp(START + CLIFF - 1);
        assertEq(vesting.releasable(), 0);
    }

    function test_VestsLinearlyAfterCliff() public {
        vm.warp(START + DURATION / 2);
        // halfway through the schedule -> ~50% vested
        assertEq(vesting.vestedAmount(uint64(block.timestamp)), TOTAL / 2);
        assertEq(vesting.releasable(), TOTAL / 2);
    }

    function test_FullyVestedAfterDuration() public {
        vm.warp(START + DURATION);
        assertEq(vesting.releasable(), TOTAL);
        vm.warp(START + DURATION + 999 days);
        assertEq(vesting.releasable(), TOTAL);
    }

    // --- release ---

    function test_ReleaseTransfersAndAccrues() public {
        vm.warp(START + DURATION / 2);
        vesting.release();

        assertEq(token.balanceOf(beneficiary), TOTAL / 2);
        assertEq(vesting.released(), TOTAL / 2);

        vm.warp(START + DURATION);
        vesting.release();
        assertEq(token.balanceOf(beneficiary), TOTAL);
        assertEq(vesting.released(), TOTAL);
    }

    function test_RevertWhen_NothingToRelease() public {
        vm.warp(START + CLIFF - 1);
        vm.expectRevert(TokenVesting.NothingToRelease.selector);
        vesting.release();
    }

    function test_ReleaseEmitsEvent() public {
        vm.warp(START + DURATION);
        vm.expectEmit(false, false, false, true);
        emit TokenVesting.TokensReleased(TOTAL);
        vesting.release();
    }

    // --- revoke ---

    function test_RevokeRefundsOwnerAndBeneficiaryKeepsVested() public {
        vm.warp(START + DURATION / 2);

        vm.prank(owner);
        vesting.revoke();

        // owner reclaims the unvested half
        assertEq(token.balanceOf(owner), TOTAL / 2);
        assertTrue(vesting.revoked());

        // beneficiary can still claim the vested half, frozen at revoke time
        vesting.release();
        assertEq(token.balanceOf(beneficiary), TOTAL / 2);
        assertEq(token.balanceOf(address(vesting)), 0);
    }

    function test_RevokeFreezesVestingAtRevokeTime() public {
        vm.warp(START + DURATION / 2);
        vm.prank(owner);
        vesting.revoke();

        // time keeps passing, but nothing more vests after revoke
        vm.warp(START + DURATION);
        assertEq(vesting.releasable(), TOTAL / 2);
    }

    function test_RevertWhen_RevokeNotRevocable() public {
        TokenVesting nonRevocable =
            new TokenVesting(IERC20(address(token)), beneficiary, START, CLIFF, DURATION, false, owner);
        vm.prank(owner);
        vm.expectRevert(TokenVesting.NotRevocable.selector);
        nonRevocable.revoke();
    }

    function test_RevertWhen_RevokeTwice() public {
        vm.startPrank(owner);
        vesting.revoke();
        vm.expectRevert(TokenVesting.AlreadyRevoked.selector);
        vesting.revoke();
        vm.stopPrank();
    }

    function test_RevertWhen_NonOwnerRevokes() public {
        vm.prank(beneficiary);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, beneficiary));
        vesting.revoke();
    }

    // --- constructor guards ---

    function test_RevertWhen_BeneficiaryZero() public {
        vm.expectRevert(TokenVesting.InvalidBeneficiary.selector);
        new TokenVesting(IERC20(address(token)), address(0), START, CLIFF, DURATION, true, owner);
    }

    function test_RevertWhen_DurationZero() public {
        vm.expectRevert(TokenVesting.InvalidDuration.selector);
        new TokenVesting(IERC20(address(token)), beneficiary, START, 0, 0, true, owner);
    }

    function test_RevertWhen_CliffExceedsDuration() public {
        vm.expectRevert(TokenVesting.CliffExceedsDuration.selector);
        new TokenVesting(IERC20(address(token)), beneficiary, START, DURATION + 1, DURATION, true, owner);
    }

    // --- fuzz ---

    function testFuzz_VestedNeverExceedsTotal(uint64 t) public view {
        assertLe(vesting.vestedAmount(t), TOTAL);
    }

    function testFuzz_VestedIsMonotonic(uint64 a, uint64 b) public view {
        vm.assume(a <= b);
        assertLe(vesting.vestedAmount(a), vesting.vestedAmount(b));
    }

    function testFuzz_ReleaseNeverExceedsVested(uint64 t) public {
        t = uint64(bound(t, START, START + DURATION));
        vm.warp(t);
        uint256 expected = vesting.releasable();
        if (expected > 0) {
            vesting.release();
            assertEq(token.balanceOf(beneficiary), expected);
        }
    }
}
