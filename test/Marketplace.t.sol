// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {Test} from "forge-std/Test.sol";
import {PoidhNFTMarketplace} from "../src/PoidhNFTMarketplace.sol";
import {MockPoidhNFT} from "./mocks/MockPoidhNFT.sol";

contract MarketplaceTest is Test {
    PoidhNFTMarketplace market;
    MockPoidhNFT v1;
    MockPoidhNFT v3;

    address seller = address(0xA11CE);
    address buyer = address(0xB0B);
    address artist = address(0xAA27);

    function setUp() public {
        v1 = new MockPoidhNFT("PoidhNFTv1");
        v3 = new MockPoidhNFT("PoidhNFTv3");

        address[] memory cols = new address[](2);
        cols[0] = address(v1);
        cols[1] = address(v3);
        market = new PoidhNFTMarketplace(cols);

        vm.deal(seller, 100 ether);
        vm.deal(buyer, 100 ether);
    }

    function testListEscrowsNFT() public {
        v1.mint(seller, 1);
        vm.startPrank(seller);
        v1.setApprovalForAll(address(market), true);
        uint256 id = market.list(address(v1), 1, 1 ether);
        vm.stopPrank();

        assertEq(id, 1);
        assertEq(v1.ownerOf(1), address(market), "escrowed");
        assertEq(market.activeListingId(address(v1), 1), 1);
    }

    function testCannotListUnsupportedCollection() public {
        MockPoidhNFT other = new MockPoidhNFT("Other");
        other.mint(seller, 1);
        vm.startPrank(seller);
        other.setApprovalForAll(address(market), true);
        vm.expectRevert(PoidhNFTMarketplace.NotSupported.selector);
        market.list(address(other), 1, 1 ether);
        vm.stopPrank();
    }

    function testCannotListTwice() public {
        v1.mint(seller, 1);
        vm.startPrank(seller);
        v1.setApprovalForAll(address(market), true);
        market.list(address(v1), 1, 1 ether);
        vm.expectRevert(PoidhNFTMarketplace.AlreadyListed.selector);
        market.list(address(v1), 1, 2 ether);
        vm.stopPrank();
    }

    function testBuyWithPullPayments() public {
        v1.mint(seller, 1);
        vm.startPrank(seller);
        v1.setApprovalForAll(address(market), true);
        uint256 id = market.list(address(v1), 1, 1 ether);
        vm.stopPrank();

        uint256 sellerBalBefore = seller.balance;

        vm.prank(buyer);
        market.buy{value: 1 ether}(id);

        assertEq(v1.ownerOf(1), buyer, "buyer owns NFT");
        // pull payment: nothing sent to seller at purchase time
        assertEq(seller.balance, sellerBalBefore, "no push payment");
        assertEq(market.proceeds(seller), 1 ether, "proceeds accrued");

        vm.prank(seller);
        market.withdraw();
        assertEq(seller.balance, sellerBalBefore + 1 ether, "seller withdrew");
        assertEq(market.proceeds(seller), 0);
    }

    function testRoyaltySplitHonoured() public {
        v3.mint(seller, 7);
        v3.setRoyalty(7, artist, 500); // 5%
        vm.startPrank(seller);
        v3.setApprovalForAll(address(market), true);
        uint256 id = market.list(address(v3), 7, 1 ether);
        vm.stopPrank();

        vm.prank(buyer);
        market.buy{value: 1 ether}(id);

        assertEq(market.proceeds(artist), 0.05 ether, "royalty accrued");
        assertEq(market.proceeds(seller), 0.95 ether, "seller remainder");
    }

    function testCancelReturnsNFT() public {
        v1.mint(seller, 2);
        vm.startPrank(seller);
        v1.setApprovalForAll(address(market), true);
        uint256 id = market.list(address(v1), 2, 1 ether);
        market.cancel(id);
        vm.stopPrank();

        assertEq(v1.ownerOf(2), seller, "returned");
        assertEq(market.activeListingId(address(v1), 2), 0);
    }

    function testNonSellerCannotCancel() public {
        v1.mint(seller, 3);
        vm.startPrank(seller);
        v1.setApprovalForAll(address(market), true);
        uint256 id = market.list(address(v1), 3, 1 ether);
        vm.stopPrank();

        vm.prank(buyer);
        vm.expectRevert(PoidhNFTMarketplace.NotSeller.selector);
        market.cancel(id);
    }

    function testCannotSelfBuy() public {
        v1.mint(seller, 4);
        vm.startPrank(seller);
        v1.setApprovalForAll(address(market), true);
        uint256 id = market.list(address(v1), 4, 1 ether);
        vm.expectRevert(PoidhNFTMarketplace.SelfBuy.selector);
        market.buy{value: 1 ether}(id);
        vm.stopPrank();
    }

    function testWrongPriceReverts() public {
        v1.mint(seller, 5);
        vm.startPrank(seller);
        v1.setApprovalForAll(address(market), true);
        uint256 id = market.list(address(v1), 5, 1 ether);
        vm.stopPrank();

        vm.prank(buyer);
        vm.expectRevert(PoidhNFTMarketplace.WrongPrice.selector);
        market.buy{value: 0.5 ether}(id);
    }

    function testDirectEthTransferRejected() public {
        vm.prank(buyer);
        (bool ok,) = address(market).call{value: 1 ether}("");
        assertFalse(ok, "direct ETH must revert");
    }

    function testWithdrawWithNoProceedsReverts() public {
        vm.prank(buyer);
        vm.expectRevert(PoidhNFTMarketplace.NoProceeds.selector);
        market.withdraw();
    }

    /// @dev pair contract may be a different Marketplace instance on same
    ///      contract address on another chain — listings are per-chain state.
    function testListingRevertsWhenNotOwner() public {
        v1.mint(seller, 6);
        vm.prank(buyer);
        // transferFrom enforces ownership; the call reverts (no escrow happens)
        vm.expectRevert();
        market.list(address(v1), 6, 1 ether);
        assertEq(market.listingCount(), 0, "no listing created");
    }
}
