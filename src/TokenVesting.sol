// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/// @title TokenVesting
/// @notice Linear ERC-20 token vesting for a single beneficiary, with an optional
///         cliff and optional owner-controlled revocation.
/// @dev Tokens are vested linearly between `start` and `start + duration`. Before the
///      cliff (`start + cliffDuration`) nothing is releasable. The vesting math is
///      balance-based: it accounts for every token currently held plus everything
///      already released, so funding the contract after deployment works as expected.
contract TokenVesting is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    /// @notice The ERC-20 token being vested.
    IERC20 public immutable token;
    /// @notice Address that receives the vested tokens.
    address public immutable beneficiary;
    /// @notice Vesting start timestamp (unix seconds).
    uint64 public immutable start;
    /// @notice Cliff timestamp; nothing releasable before this point.
    uint64 public immutable cliff;
    /// @notice Total vesting duration in seconds, measured from `start`.
    uint64 public immutable duration;
    /// @notice Whether the owner may revoke and reclaim unvested tokens.
    bool public immutable revocable;

    /// @notice Amount of tokens already released to the beneficiary.
    uint256 public released;
    /// @notice Whether the grant has been revoked.
    bool public revoked;

    event TokensReleased(uint256 amount);
    event VestingRevoked(uint256 refundedAmount);

    error InvalidBeneficiary();
    error InvalidDuration();
    error CliffExceedsDuration();
    error NothingToRelease();
    error NotRevocable();
    error AlreadyRevoked();

    /// @param token_ ERC-20 token to vest.
    /// @param beneficiary_ Recipient of the vested tokens.
    /// @param start_ Vesting start (unix seconds).
    /// @param cliffDuration_ Cliff length in seconds, measured from `start_`.
    /// @param duration_ Total vesting length in seconds, measured from `start_`.
    /// @param revocable_ If true, the owner can revoke and reclaim unvested tokens.
    /// @param owner_ Initial owner (only relevant when `revocable_` is true).
    constructor(
        IERC20 token_,
        address beneficiary_,
        uint64 start_,
        uint64 cliffDuration_,
        uint64 duration_,
        bool revocable_,
        address owner_
    ) Ownable(owner_) {
        if (beneficiary_ == address(0)) revert InvalidBeneficiary();
        if (duration_ == 0) revert InvalidDuration();
        if (cliffDuration_ > duration_) revert CliffExceedsDuration();

        token = token_;
        beneficiary = beneficiary_;
        start = start_;
        duration = duration_;
        cliff = start_ + cliffDuration_;
        revocable = revocable_;
    }

    /// @notice Releases all currently vested-but-unreleased tokens to the beneficiary.
    function release() external nonReentrant {
        uint256 amount = releasable();
        if (amount == 0) revert NothingToRelease();

        released += amount;
        emit TokensReleased(amount);
        token.safeTransfer(beneficiary, amount);
    }

    /// @notice Revokes the grant: the beneficiary keeps everything vested so far,
    ///         and the owner reclaims the remainder.
    /// @dev After revocation, vesting is frozen at the revoke-time vested amount, so
    ///      the beneficiary can still `release()` what was vested up to that moment.
    function revoke() external onlyOwner nonReentrant {
        if (!revocable) revert NotRevocable();
        if (revoked) revert AlreadyRevoked();

        uint256 unreleased = releasable();
        uint256 refund = token.balanceOf(address(this)) - unreleased;

        revoked = true;
        emit VestingRevoked(refund);

        if (refund > 0) {
            token.safeTransfer(owner(), refund);
        }
    }

    /// @notice Tokens that can be released right now.
    function releasable() public view returns (uint256) {
        return vestedAmount(uint64(block.timestamp)) - released;
    }

    /// @notice Total amount vested by a given timestamp (including already released).
    /// @param timestamp The point in time to evaluate, in unix seconds.
    function vestedAmount(uint64 timestamp) public view returns (uint256) {
        uint256 totalAllocation = token.balanceOf(address(this)) + released;

        // Once revoked, `balance == unreleased` so total == vested-at-revoke: frozen.
        if (revoked) return totalAllocation;
        if (timestamp < cliff) return 0;
        if (timestamp >= start + duration) return totalAllocation;
        return (totalAllocation * (timestamp - start)) / duration;
    }
}
