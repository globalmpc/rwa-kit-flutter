/// See what a signing request lets someone do with a Flutter wallet's tokens, before the user
/// signs.
///
/// Read the request with [findGrantsInTypedData] (`eth_signTypedData_v4`), [findGrantsInCall]
/// (`eth_sendTransaction`), [findGrantsInCalls] (`wallet_sendCalls`) or
/// [findGrantsInAuthorization] (EIP-7702), and show the [GrantCheck] with [GrantNotice]. For a
/// signature, sign [GrantCheck.digest], so the request the user saw is the one signed. Optionally
/// look up what sits at a grantee's address with [granteeCode].
///
/// Pure Dart and one Material card: no native code, no network calls of its own, no keys.
library;

export 'src/call_grants.dart'
    show
        EvmCall,
        findGrantsInAuthorization,
        findGrantsInCall,
        findGrantsInCalls;
export 'src/grant.dart'
    show
        GrantCheck,
        GrantKind,
        GrantTerm,
        GrantsFound,
        KnownShape,
        Malformed,
        NoGrantInKnownShape,
        TokenGrant,
        Unrecognised;
export 'src/grant_notice.dart' show GrantNotice, permit2Address;
export 'src/grantee_code.dart' show GranteeCode, granteeCode, granteeCodesFor;
export 'src/strings.dart' show ApprovalGuardStrings;
export 'src/typed_data_grants.dart' show findGrantsInTypedData;
