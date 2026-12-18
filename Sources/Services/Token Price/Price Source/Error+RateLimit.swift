import Foundation
import RequestPool
import WalletKit

extension Error {
    /// Whether a source failed because it can't serve the token (not listed, a reverting contract
    /// call, an empty result), not because of a transient fault. Rate limits never count.
    var isSourceUnavailable: Bool {
        guard !isRateLimited else {
            return false
        }

        switch self as any Error {
        case is TokenNotListed:
            return true
        case let BlockchainClientError.rpcError(_, message):
            return message.localizedCaseInsensitiveContains("revert")
        case let BlockchainClientError.decodingFailed(reason):
            return reason.hasPrefix("empty")
        default:
            return false
        }
    }

    /// Whether a price source failed because its provider is rate-limiting this app.
    var isRateLimited: Bool {
        isQuotaExceeded
    }

    /// Whether the request gave up in a queue or was refused for quota: it can be asked again later as it is.
    var isProviderBusy: Bool {
        switch self as any Error {
        case BlockchainClientError.interrupted(.queueTimeout), BlockchainClientError.notSent(.queueTimeout),
             RequestPoolError.interrupted(.queueTimeout), RequestPoolError.notSent(.queueTimeout):
            true
        case let error as PartialBalanceUpdateError:
            !error.errors.isEmpty && error.errors.allSatisfy(\.isProviderBusy)
        default:
            isRateLimited
        }
    }

    /// Whether the provider as a whole is failing, so asking about other assets would fail too: rate limiting, a
    /// full queue, or a server error, from a node or an HTTP API (replaying has already given up on it by now).
    var isProviderWide: Bool {
        if isProviderBusy {
            return true
        }

        return switch self as any Error {
        case BlockchainClientError.serverError: true
        case let TransportError.status(reply): reply.status >= 500
        default: false
        }
    }

    /// Whether asking again later may work: the provider is failing or couldn't be reached.
    var isTransient: Bool {
        if isProviderWide {
            return true
        }

        return switch self as any Error {
        case BlockchainClientError.transportError, TransportError.connection: true
        default: false
        }
    }

    /// When the quota that refused this request renews, if known.
    var quotaResumesAt: Date? {
        switch self as any Error {
        case let BlockchainClientError.interrupted(.paused(_, date)),
             let BlockchainClientError.notSent(.paused(_, date)),
             let RequestPoolError.interrupted(.paused(_, date)),
             let RequestPoolError.notSent(.paused(_, date)):
            date
        case let BlockchainClientError.quotaExceeded(_, _, retryAfter):
            retryAfter.map { .now.addingTimeInterval($0 / .seconds(1)) }
        case let TransportError.quota(signal, _):
            switch signal.end {
            case let .after(delay): .now.addingTimeInterval(delay / .seconds(1))
            case let .at(date): date
            case .unknown: nil
            }

        default:
            nil
        }
    }

    /// Whether CoinGecko rejected a request for asking about more contracts than the plan allows: HTTP 400 with
    /// its error code 10012, at the top level or under `status`.
    var isBatchSizeRejection: Bool {
        guard case let TransportError.status(reply) = self as any Error, reply.status == 400,
              let body = try? JSONSerialization.jsonObject(with: reply.data) as? [String: Any]
        else {
            return false
        }

        let status = body["status"] as? [String: Any]
        return (body["error_code"] as? Int) == 10_012 || (status?["error_code"] as? Int) == 10_012
    }
}
