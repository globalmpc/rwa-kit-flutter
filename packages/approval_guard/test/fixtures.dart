// Reference vectors computed with viem 2.57.4 (hashTypedData, hashAuthorization), an
// implementation independent of this package. The mail digest is the one in the EIP-712
// specification. Addresses other than Permit2, the USDC and DAI contracts that verify the permits
// and the transfer authorization, and those of the specification's mail example are synthetic. The
// Permit2 token fields use 0x7777... and 0x8888...: a secret scanner reads a real address after
// "token" as a key.

/// Typed data requests and their EIP-712 digests, by name.
const Map<String, ({String json, String digest})> typedFixtures = {
  'mail': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"version","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"Person":[{"name":"name","type":"string"},{"name":"wallet","type":"address"}],"Mail":[{"name":"from","type":"Person"},{"name":"to","type":"Person"},{"name":"contents","type":"string"}]},"primaryType":"Mail","domain":{"name":"Ether Mail","version":"1","chainId":1,"verifyingContract":"0xCcCCccccCCCCcCCCCCCcCcCccCcCCCcCcccccccC"},"message":{"from":{"name":"Cow","wallet":"0xCD2a3d9F938E13CD947Ec05AbC7FE734Df8DD826"},"to":{"name":"Bob","wallet":"0xbBbBBBBbbBBBbbbBbbBbbbbBBbBbbbbBbBbbBBbB"},"contents":"Hello, Bob!"}}''',
    digest:
        '0xbe609aee343fb3c4b28e1df9e632fca64fcfaede20f02e86244efddf30957bd2',
  ),
  'permit': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"version","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"Permit":[{"name":"owner","type":"address"},{"name":"spender","type":"address"},{"name":"value","type":"uint256"},{"name":"nonce","type":"uint256"},{"name":"deadline","type":"uint256"}]},"primaryType":"Permit","domain":{"name":"USD Coin","version":"2","chainId":1,"verifyingContract":"0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"},"message":{"owner":"0x1111111111111111111111111111111111111111","spender":"0x2222222222222222222222222222222222222222","value":"115792089237316195423570985008687907853269984665640564039457584007913129639935","nonce":0,"deadline":1798761600}}''',
    digest:
        '0x85bd229f61792f08ed7aa6d8b8297e20d8408afc2b82b9c27a2e07f54080ef47',
  ),
  'daiPermit': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"version","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"Permit":[{"name":"holder","type":"address"},{"name":"spender","type":"address"},{"name":"nonce","type":"uint256"},{"name":"expiry","type":"uint256"},{"name":"allowed","type":"bool"}]},"primaryType":"Permit","domain":{"name":"Dai Stablecoin","version":"1","chainId":1,"verifyingContract":"0x6B175474E89094C44Da98b954EedeAC495271d0F"},"message":{"holder":"0x1111111111111111111111111111111111111111","spender":"0x2222222222222222222222222222222222222222","nonce":3,"expiry":0,"allowed":true}}''',
    digest:
        '0x16622c9711686a6a5b9837514428db568e44362d3a343aa58a94ff4b392d8130',
  ),
  'permitSingle': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"PermitDetails":[{"name":"token","type":"address"},{"name":"amount","type":"uint160"},{"name":"expiration","type":"uint48"},{"name":"nonce","type":"uint48"}],"PermitSingle":[{"name":"details","type":"PermitDetails"},{"name":"spender","type":"address"},{"name":"sigDeadline","type":"uint256"}]},"primaryType":"PermitSingle","domain":{"name":"Permit2","chainId":56,"verifyingContract":"0x000000000022D473030F116dDEE9F6B43aC78BA3"},"message":{"details":{"token":"0x7777777777777777777777777777777777777777","amount":"1461501637330902918203684832716283019655932542975","expiration":1767225600,"nonce":0},"spender":"0x2222222222222222222222222222222222222222","sigDeadline":"1765584000"}}''',
    digest:
        '0xa11058c424bd89d1d7284f4faeda082992dd13414b9d7b0ef58e365829fcde4b',
  ),
  'permitBatch': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"PermitDetails":[{"name":"token","type":"address"},{"name":"amount","type":"uint160"},{"name":"expiration","type":"uint48"},{"name":"nonce","type":"uint48"}],"PermitBatch":[{"name":"details","type":"PermitDetails[]"},{"name":"spender","type":"address"},{"name":"sigDeadline","type":"uint256"}]},"primaryType":"PermitBatch","domain":{"name":"Permit2","chainId":56,"verifyingContract":"0x000000000022D473030F116dDEE9F6B43aC78BA3"},"message":{"details":[{"token":"0x7777777777777777777777777777777777777777","amount":"1000000","expiration":0,"nonce":1},{"token":"0x8888888888888888888888888888888888888888","amount":"0","expiration":1767225600,"nonce":2}],"spender":"0x2222222222222222222222222222222222222222","sigDeadline":"1765584000"}}''',
    digest:
        '0xea9551f8f15a5e5a819b5085879216212d3fc3c0b2463dc2c6167b7e08b7ad9b',
  ),
  'permitTransfer': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"TokenPermissions":[{"name":"token","type":"address"},{"name":"amount","type":"uint256"}],"PermitTransferFrom":[{"name":"permitted","type":"TokenPermissions"},{"name":"spender","type":"address"},{"name":"nonce","type":"uint256"},{"name":"deadline","type":"uint256"}]},"primaryType":"PermitTransferFrom","domain":{"name":"Permit2","chainId":56,"verifyingContract":"0x000000000022D473030F116dDEE9F6B43aC78BA3"},"message":{"permitted":{"token":"0x7777777777777777777777777777777777777777","amount":"2500000"},"spender":"0x2222222222222222222222222222222222222222","nonce":"77","deadline":"1765584000"}}''',
    digest:
        '0xda8d9d3e22da9d98cd335f2babcba7d92336422f611eccf2cec22d8d6922ad81',
  ),
  'permitBatchTransfer': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"TokenPermissions":[{"name":"token","type":"address"},{"name":"amount","type":"uint256"}],"PermitBatchTransferFrom":[{"name":"permitted","type":"TokenPermissions[]"},{"name":"spender","type":"address"},{"name":"nonce","type":"uint256"},{"name":"deadline","type":"uint256"}]},"primaryType":"PermitBatchTransferFrom","domain":{"name":"Permit2","chainId":56,"verifyingContract":"0x000000000022D473030F116dDEE9F6B43aC78BA3"},"message":{"permitted":[{"token":"0x7777777777777777777777777777777777777777","amount":"1"},{"token":"0x8888888888888888888888888888888888888888","amount":"115792089237316195423570985008687907853269984665640564039457584007913129639935"}],"spender":"0x2222222222222222222222222222222222222222","nonce":"78","deadline":"1765584000"}}''',
    digest:
        '0x3b050dede84825369b7da57189d7ab742881d19fe5b26165b3f73541885b3236',
  ),
  'permitWitness': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"TokenPermissions":[{"name":"token","type":"address"},{"name":"amount","type":"uint256"}],"MockWitness":[{"name":"value","type":"uint256"},{"name":"person","type":"address"},{"name":"test","type":"bool"}],"PermitWitnessTransferFrom":[{"name":"permitted","type":"TokenPermissions"},{"name":"spender","type":"address"},{"name":"nonce","type":"uint256"},{"name":"deadline","type":"uint256"},{"name":"witness","type":"MockWitness"}]},"primaryType":"PermitWitnessTransferFrom","domain":{"name":"Permit2","chainId":56,"verifyingContract":"0x000000000022D473030F116dDEE9F6B43aC78BA3"},"message":{"permitted":{"token":"0x7777777777777777777777777777777777777777","amount":"5000000"},"spender":"0x2222222222222222222222222222222222222222","nonce":"9","deadline":"1765584000","witness":{"value":"10000000","person":"0x1111111111111111111111111111111111111111","test":true}}}''',
    digest:
        '0x8a83958603c431a052edaea0865e3d28222955a0edbdb2915b330955ad4a88f3',
  ),
  // Permit2 with a witness that is not a struct: Permit2 checks neither the witness nor its type.
  'permitWitnessBool': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"TokenPermissions":[{"name":"token","type":"address"},{"name":"amount","type":"uint256"}],"PermitWitnessTransferFrom":[{"name":"permitted","type":"TokenPermissions"},{"name":"spender","type":"address"},{"name":"nonce","type":"uint256"},{"name":"deadline","type":"uint256"},{"name":"enabled","type":"bool"}]},"primaryType":"PermitWitnessTransferFrom","domain":{"name":"Permit2","chainId":56,"verifyingContract":"0x000000000022D473030F116dDEE9F6B43aC78BA3"},"message":{"permitted":{"token":"0x7777777777777777777777777777777777777777","amount":"5000000"},"spender":"0x2222222222222222222222222222222222222222","nonce":"9","deadline":"1765584000","enabled":true}}''',
    digest:
        '0x762d530443175ea27629d24972d4015f174950dcb1c8bcc52cf5a0212087027d',
  ),
  'transferAuthorization': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"version","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"TransferWithAuthorization":[{"name":"from","type":"address"},{"name":"to","type":"address"},{"name":"value","type":"uint256"},{"name":"validAfter","type":"uint256"},{"name":"validBefore","type":"uint256"},{"name":"nonce","type":"bytes32"}]},"primaryType":"TransferWithAuthorization","domain":{"name":"USD Coin","version":"2","chainId":1,"verifyingContract":"0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"},"message":{"from":"0x1111111111111111111111111111111111111111","to":"0x2222222222222222222222222222222222222222","value":"1000000","validAfter":0,"validBefore":1765584000,"nonce":"0xabababababababababababababababababababababababababababababababab"}}''',
    digest:
        '0xa80e826d76cf755f02897014a693d3f668b7582885a683f3c64db2ea33b85f1c',
  ),
  'receiveAuthorization': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"version","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"ReceiveWithAuthorization":[{"name":"from","type":"address"},{"name":"to","type":"address"},{"name":"value","type":"uint256"},{"name":"validAfter","type":"uint256"},{"name":"validBefore","type":"uint256"},{"name":"nonce","type":"bytes32"}]},"primaryType":"ReceiveWithAuthorization","domain":{"name":"USD Coin","version":"2","chainId":1,"verifyingContract":"0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"},"message":{"from":"0x1111111111111111111111111111111111111111","to":"0x2222222222222222222222222222222222222222","value":"2500000","validAfter":1765000000,"validBefore":1765584000,"nonce":"0xcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcdcd"}}''',
    digest:
        '0xc376e1a587ff690b74aa4f39d320e91bea02a8b27384a346ac49214bcef15903',
  ),
  'cancelAuthorization': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"version","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"CancelAuthorization":[{"name":"authorizer","type":"address"},{"name":"nonce","type":"bytes32"}]},"primaryType":"CancelAuthorization","domain":{"name":"USD Coin","version":"2","chainId":1,"verifyingContract":"0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"},"message":{"authorizer":"0x1111111111111111111111111111111111111111","nonce":"0xefefefefefefefefefefefefefefefefefefefefefefefefefefefefefefefef"}}''',
    digest:
        '0xcbaf289c96c619231b578e46929c55b969a71ba896413442d708ba7f6a84d07a',
  ),
  'permitBatchWitness': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"verifyingContract","type":"address"}],"TokenPermissions":[{"name":"token","type":"address"},{"name":"amount","type":"uint256"}],"MockWitness":[{"name":"value","type":"uint256"},{"name":"person","type":"address"},{"name":"test","type":"bool"}],"PermitBatchWitnessTransferFrom":[{"name":"permitted","type":"TokenPermissions[]"},{"name":"spender","type":"address"},{"name":"nonce","type":"uint256"},{"name":"deadline","type":"uint256"},{"name":"witness","type":"MockWitness"}]},"primaryType":"PermitBatchWitnessTransferFrom","domain":{"name":"Permit2","chainId":56,"verifyingContract":"0x000000000022D473030F116dDEE9F6B43aC78BA3"},"message":{"permitted":[{"token":"0x7777777777777777777777777777777777777777","amount":"3000000"},{"token":"0x8888888888888888888888888888888888888888","amount":"4000000"}],"spender":"0x2222222222222222222222222222222222222222","nonce":"11","deadline":"1765584000","witness":{"value":"20000000","person":"0x1111111111111111111111111111111111111111","test":false}}}''',
    digest:
        '0x3dc49c34464706fe5175e462d9516b46f42ec7dbe26f6bdc6a22dbcbcfa21158',
  ),
  'coverage': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"},{"name":"chainId","type":"uint256"},{"name":"salt","type":"bytes32"}],"Leg":[{"name":"tags","type":"bytes4[2]"},{"name":"note","type":"string"},{"name":"delta","type":"int128"}],"Order":[{"name":"legs","type":"Leg[]"},{"name":"grid","type":"uint8[][]"},{"name":"payload","type":"bytes"},{"name":"flag","type":"bool"},{"name":"salt","type":"bytes32"}]},"primaryType":"Order","domain":{"name":"Coverage","chainId":97,"salt":"0x0101010101010101010101010101010101010101010101010101010101010101"},"message":{"legs":[{"tags":["0xdeadbeef","0x00000001"],"note":"caf\u00e9 \ud83d\ude80","delta":"-170141183460469231731687303715884105728"},{"tags":["0x01020304","0xffffffff"],"note":"","delta":42}],"grid":[[1,2],[],[255]],"payload":"0x","flag":false,"salt":"0x9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f9f"}}''',
    digest:
        '0x3fba562e88ea7d7043d36f162fa7bde3f4c008f2854e2fab2162182706f2c184',
  ),
  'domainOnly': (
    json:
        r'''{"types":{"EIP712Domain":[{"name":"name","type":"string"}]},"primaryType":"EIP712Domain","domain":{"name":"Only"},"message":{}}''',
    digest:
        '0x7b4b00c6964d807890377c4f89ef05600517e347123019243289a03ca0fa474b',
  ),
};

/// EIP-7702 authorizations and their hashes, by name.
final Map<String, ({int chainId, String address, BigInt nonce, String hash})>
authorizationFixtures = {
  'bsc': (
    chainId: 56,
    address: '0x5555555555555555555555555555555555555555',
    nonce: BigInt.parse('7'),
    hash: '0xc98d2306ab7d7588b961a1c65fcdab55943f241fc4aa2f89a928f4891389c12b',
  ),
  'everyChain': (
    chainId: 0,
    address: '0x5555555555555555555555555555555555555555',
    nonce: BigInt.parse('0'),
    hash: '0x5f881d7ad8025f00e84e2693f6c6b28ad8d69862f118c8d6e712c25ae8bdba51',
  ),
  'bigNonce': (
    chainId: 1,
    address: '0x0000000000000000000000000000000000000000',
    // The largest nonce EIP-7702 accepts: an authorization with 2^64 - 1 is skipped.
    nonce: BigInt.parse('18446744073709551614'),
    hash: '0x9c7435058d1243ac334b777bf151569ae12db1e7eae2b1b334d034f25c74ae8b',
  ),
};

/// Function selectors, by signature.
const Map<String, String> selectorFixtures = {
  'approve(address,uint256)': '0x095ea7b3',
  'increaseAllowance(address,uint256)': '0x39509351',
  'increaseApproval(address,uint256)': '0xd73dd623',
  'decreaseAllowance(address,uint256)': '0xa457c2d7',
  'setApprovalForAll(address,bool)': '0xa22cb465',
  'approve(address,address,uint160,uint48)': '0x87517c45',
  'authorizeOperator(address)': '0x959b8c3f',
  'revokeOperator(address)': '0xfad8b32a',
  'transfer(address,uint256)': '0xa9059cbb',
  'transferFrom(address,address,uint256)': '0x23b872dd',
};
