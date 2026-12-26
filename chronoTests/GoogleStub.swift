@preconcurrency import AppAuth
import Foundation

// The data here is fixed, so a crash means the stub itself is wrong.
// swiftlint:disable force_cast force_try

enum GoogleStub {
    static let client = GoogleClient(id: "client-id", secret: "client-secret")
    static let allScopes = "openid https://www.googleapis.com/auth/userinfo.email \(GoogleClient.calendarScope)"

    static func tokenReply(
        id: String, email: String, scope: String = allScopes, nonce: String? = nil, expiresIn: Int = 3600
    ) -> [String: Any] {
        let now = Int(Date.now.timeIntervalSince1970)
        var claims: [String: Any] = [
            "iss": "https://accounts.google.com", "aud": client.id, "sub": id, "email": email,
            "iat": now, "exp": now + 3600,
        ]
        claims["nonce"] = nonce
        return [
            "access_token": "access-\(id)", "refresh_token": "refresh-\(id)", "token_type": "Bearer",
            "expires_in": expiresIn, "scope": scope, "id_token": "\(encode(["alg": "none"])).\(encode(claims)).c2ln",
        ]
    }

    static func tokenBody(id: String, email: String, accessToken: String? = nil, nonce: String? = nil) -> Data {
        var reply = tokenReply(id: id, email: email, nonce: nonce)
        if let accessToken { reply["access_token"] = accessToken }
        return try! JSONSerialization.data(withJSONObject: reply)
    }

    @MainActor static func authState(
        id: String, email: String, scope: String = allScopes, refreshToken: String? = nil, expiresIn: Int = 3600
    ) -> OIDAuthState {
        let url = URL(string: "https://example.com")!
        let request = OIDAuthorizationRequest(
            configuration: OIDServiceConfiguration(authorizationEndpoint: url, tokenEndpoint: url),
            clientId: client.id, clientSecret: client.secret, scopes: nil, redirectURL: url,
            responseType: OIDResponseTypeCode, additionalParameters: nil)
        let response = OIDAuthorizationResponse(request: request, parameters: ["code": "code" as NSString])
        var reply = tokenReply(id: id, email: email, scope: scope, expiresIn: expiresIn)
        if let refreshToken { reply["refresh_token"] = refreshToken }
        return OIDAuthState(
            authorizationResponse: response,
            tokenResponse: OIDTokenResponse(
                request: response.tokenExchangeRequest()!, parameters: reply.mapValues { $0 as! NSObject & NSCopying }))
    }

    private static func encode(_ json: [String: Any]) -> String {
        try! JSONSerialization.data(withJSONObject: json).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// swiftlint:enable force_cast force_try
