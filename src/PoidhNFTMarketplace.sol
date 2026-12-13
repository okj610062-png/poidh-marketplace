// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

interface IERC721 {
    function ownerOf(uint256 tokenId) external view returns (address);
    function safeTransferFrom(address from, address to, uint256 tokenId) external;
    function transferFrom(address from, address to, uint256 tokenId) external;
}

interface IERC2981 {
    function royaltyInfo(uint256 tokenId, uint256 salePrice)
        external
        view
        returns (address receiver, uint256 royaltyAmount);
}

/// @title PoidhNFTMarketplace
/// @notice Immutable, permissionless marketplace for poidh NFTs.
///         NFTs are held in escrow while listed. Proceeds accrue in-contract
///         (mandatory pull payments) and are claimed by sellers/royalty
///         receivers via separate withdrawal transactions.
/// @dev No admin, no upgradeability, no fees, no proxies.
contract PoidhNFTMarketplace {
    struct Listing {
        address seller;
        address nft;
        uint256 tokenId;
        uint256 price;
    }

    /// @dev listingId => Listing
    mapping(uint256 => Listing) public listings;

    /// @dev keccak256(nft, tokenId) => listingId + 1 (0 = not listed)
    mapping(bytes32 => uint256) private _activeListing;

    /// @dev withdrawable ETH per account (pull payments)
    mapping(address => uint256) public proceeds;

    /// @dev supported NFT collections only
    mapping(address => bool) public supportedCollection;

    uint256 public listingCount;

    event Listed(uint256 indexed listingId, address indexed seller, address indexed nft, uint256 tokenId, uint256 price);
    event Cancelled(uint256 indexed listingId, address indexed seller);
    event Purchased(uint256 indexed listingId, address indexed buyer, address indexed seller, uint256 price);
    event ProceedsWithdrawn(address indexed account, uint256 amount);

    error NotSupported();
    error NotOwner();
    error AlreadyListed();
    error NotListed();
    error NotSeller();
    error WrongPrice();
    error ZeroPrice();
    error SelfBuy();
    error TransferFailed();
    error NoProceeds();
    error DirectPaymentNotAllowed();

    constructor(address[] memory collections) {
        for (uint256 i; i < collections.length; ++i) {
            supportedCollection[collections[i]] = true;
        }
    }

    // ---------------------------------------------------------------- listing

    function list(address nft, uint256 tokenId, uint256 price) external returns (uint256 listingId) {
        if (!supportedCollection[nft]) revert NotSupported();
        if (price == 0) revert ZeroPrice();
        bytes32 key = keccak256(abi.encodePacked(nft, tokenId));
        if (_activeListing[key] != 0) revert AlreadyListed();

        // escrow: pull the NFT into this contract
        IERC721(nft).transferFrom(msg.sender, address(this), tokenId);

        listingId = ++listingCount;
        listings[listingId] = Listing({seller: msg.sender, nft: nft, tokenId: tokenId, price: price});
        _activeListing[key] = listingId;

        emit Listed(listingId, msg.sender, nft, tokenId, price);
    }

    function cancel(uint256 listingId) external {
        Listing memory l = listings[listingId];
        if (l.seller == address(0)) revert NotListed();
        if (l.seller != msg.sender) revert NotSeller();

        delete listings[listingId];
        delete _activeListing[keccak256(abi.encodePacked(l.nft, l.tokenId))];

        IERC721(l.nft).transferFrom(address(this), l.seller, l.tokenId);

        emit Cancelled(listingId, msg.sender);
    }

    // --------------------------------------------------------------- purchase

    function buy(uint256 listingId) external payable {
        Listing memory l = listings[listingId];
        if (l.seller == address(0)) revert NotListed();
        if (msg.sender == l.seller) revert SelfBuy();
        if (msg.value != l.price) revert WrongPrice();

        delete listings[listingId];
        delete _activeListing[keccak256(abi.encodePacked(l.nft, l.tokenId))];

        // royalties (ERC2981) where supported — paid via pull payments
        uint256 royaltyAmount;
        address royaltyReceiver;
        (bool ok, bytes memory data) =
            l.nft.staticcall(abi.encodeWithSelector(IERC2981.royaltyInfo.selector, l.tokenId, l.price));
        if (ok && data.length >= 64) {
            (royaltyReceiver, royaltyAmount) = abi.decode(data, (address, uint256));
            if (royaltyAmount > l.price) royaltyAmount = l.price;
        }

        if (royaltyAmount != 0 && royaltyReceiver != address(0)) {
            proceeds[royaltyReceiver] += royaltyAmount;
        }
        proceeds[l.seller] += l.price - royaltyAmount;

        // NFT leaves escrow to the buyer
        IERC721(l.nft).transferFrom(address(this), msg.sender, l.tokenId);

        emit Purchased(listingId, msg.sender, l.seller, l.price);
    }

    // -------------------------------------------------------------- proceeds

    function withdraw() external {
        uint256 amount = proceeds[msg.sender];
        if (amount == 0) revert NoProceeds();

        proceeds[msg.sender] = 0;
        (bool sent,) = payable(msg.sender).call{value: amount}("");
        if (!sent) revert TransferFailed();

        emit ProceedsWithdrawn(msg.sender, amount);
    }

    // ----------------------------------------------------------------- views

    function activeListingId(address nft, uint256 tokenId) external view returns (uint256) {
        return _activeListing[keccak256(abi.encodePacked(nft, tokenId))];
    }

    /// @dev Purchases must go through buy() so pull payments stay mandatory.
    receive() external payable {
        revert DirectPaymentNotAllowed();
    }

    fallback() external payable {
        revert DirectPaymentNotAllowed();
    }
}
