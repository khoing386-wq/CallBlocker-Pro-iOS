import Foundation
import IdentityLookup

/// IdentityLookup Message Filter Extension — Lọc tin nhắn rác, lừa đảo, OTP, đơn hàng & khuyến mãi 100% offline.
/// Không gửi bất kỳ nội dung tin nhắn nào lên máy chủ bên ngoài (bảo mật tuyệt đối).
final class MessageFilterExtension: ILMessageFilterExtension {}

extension MessageFilterExtension: ILMessageFilterQueryHandling {
    func handle(
        _ queryRequest: ILMessageFilterQueryRequest,
        context: ILMessageFilterExtensionContext,
        completion: @escaping (ILMessageFilterQueryResponse) -> Void
    ) {
        let config = SharedContainer.loadSMSConfig()
        let verdict = SMSFilterEngine.evaluate(
            sender: queryRequest.sender,
            body: queryRequest.messageBody,
            config: config
        )

        let response = ILMessageFilterQueryResponse()
        switch verdict.category {
        case .allow:
            response.action = .allow
            response.subAction = .none
        case .junk:
            response.action = .junk
            response.subAction = .none
        case .transactionFinance:
            response.action = .transaction
            response.subAction = .transactionalFinance
        case .transactionOrders:
            response.action = .transaction
            response.subAction = .transactionalOrders
        case .transactionCarrier:
            response.action = .transaction
            response.subAction = .transactionalCarrier
        case .transactionGovernment:
            response.action = .transaction
            response.subAction = .transactionalPublicServices
        case .transactionOther:
            response.action = .transaction
            response.subAction = .transactionalOthers
        case .promotionOffers:
            response.action = .promotion
            response.subAction = .promotionalOffers
        case .promotionCoupons:
            response.action = .promotion
            response.subAction = .promotionalCoupons
        case .promotionOther:
            response.action = .promotion
            response.subAction = .promotionalOthers
        }

        completion(response)
    }
}

extension MessageFilterExtension: ILMessageFilterCapabilitiesQueryHandling {
    func handle(
        _ capabilitiesQueryRequest: ILMessageFilterCapabilitiesQueryRequest,
        context: ILMessageFilterExtensionContext,
        completion: @escaping (ILMessageFilterCapabilitiesQueryResponse) -> Void
    ) {
        let response = ILMessageFilterCapabilitiesQueryResponse()
        response.transactionalSubActions = [
            .transactionalFinance,
            .transactionalOrders,
            .transactionalCarrier,
            .transactionalPublicServices,
            .transactionalOthers
        ]
        response.promotionalSubActions = [
            .promotionalOffers,
            .promotionalCoupons,
            .promotionalOthers
        ]
        completion(response)
    }
}
