// Huawei purchases selected by [stores].android = "huawei". The builder
// resolves the pinned HMS In-App Purchases SDK and its dependencies, for a game in
// AppGallery, on a phone with HMS Core (Huawei's own phones). Products are
// consumable or non-consumable in AppGallery Connect: both kinds are asked
// for, and each is bought as the kind it is. A consumable is consumed when
// the game finishes it (bought again); a non-consumable is owned for good
// as soon as it's paid (nothing to acknowledge). The purchase window and
// the HUAWEI ID sign-in come back to the activity (engine.Game).
package engine;

import android.app.Activity;
import android.content.Intent;
import com.huawei.hms.iap.Iap;
import com.huawei.hms.iap.IapApiException;
import com.huawei.hms.iap.IapClient;
import com.huawei.hms.iap.entity.ConsumeOwnedPurchaseReq;
import com.huawei.hms.iap.entity.OrderStatusCode;
import com.huawei.hms.iap.entity.OwnedPurchasesReq;
import com.huawei.hms.iap.entity.ProductInfo;
import com.huawei.hms.iap.entity.ProductInfoReq;
import com.huawei.hms.iap.entity.PurchaseIntentReq;
import com.huawei.hms.iap.entity.PurchaseResultInfo;
import com.huawei.hms.support.api.client.Status;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.json.JSONObject;

final class PayHuawei implements Pay.Store {
    private static final int SIGN_IN = 0x4855; // (request codes for the windows HMS opens)
    private static final int PURCHASE = 0x4856;
    private static final int[] KINDS = {IapClient.PriceType.IN_APP_CONSUMABLE, IapClient.PriceType.IN_APP_NONCONSUMABLE};
    private IapClient client;
    private boolean ready, asked_sign_in;
    private List<String> want; // products asked for before it was ready
    private String buying = ""; // the product whose window is open
    private final Map<String, Integer> kinds = new ConcurrentHashMap<>(); // product -> its price type

    @Override
    public void start(Activity a) {
        client = Iap.getIapClient(a);
        check(a);
    }

    // Purchases work here (HMS Core, a HUAWEI ID signed in, a country IAP
    // sells in)? Not signed in: the sign-in window, once.
    private void check(Activity a) {
        client.isEnvReady().addOnSuccessListener(r -> {
                               ready = true;
                               Pay.push("READY");
                               if (want != null)
                                   products(want);
                               want = null;
                           })
            .addOnFailureListener(e -> {
                if (e instanceof IapApiException) {
                    IapApiException x = (IapApiException)e;
                    Status s = x.getStatus();
                    if (x.getStatusCode() == OrderStatusCode.ORDER_HWID_NOT_LOGIN && s != null && s.hasResolution() && !asked_sign_in) {
                        asked_sign_in = true;
                        try {
                            s.startResolutionForResult(a, SIGN_IN);
                            return;
                        } catch (Exception ignored) {
                        }
                    }
                }
                Pay.push("UNAVAILABLE", why(e));
            });
    }

    @Override
    public void products(List<String> ids) {
        if (!ready) {
            want = ids;
            return;
        }
        if (ids.isEmpty())
            return;
        for (int kind : KINDS) {
            ProductInfoReq req = new ProductInfoReq();
            req.setPriceType(kind);
            req.setProductIds(ids);
            client.obtainProductInfo(req).addOnSuccessListener(r -> {
                                             if (r.getProductInfoList() == null)
                                                 return;
                                             for (ProductInfo p : r.getProductInfoList()) {
                                                 kinds.put(p.getProductId(), p.getPriceType());
                                                 Pay.push("PRODUCT", p.getProductId(), p.getProductName(), p.getPrice(), p.getMicrosPrice(), p.getCurrency(), p.getProductDesc());
                                             }
                                         })
                .addOnFailureListener(e -> Pay.push("FAILED", "", "products: " + why(e)));
        }
    }

    @Override
    public void buy(Activity a, String id) {
        Integer kind = kinds.get(id);
        if (kind == null) {
            Pay.push("FAILED", id, "not known to AppGallery (yet): pay.products first, and the id as in AppGallery Connect");
            return;
        }
        buying = id;
        PurchaseIntentReq req = new PurchaseIntentReq();
        req.setProductId(id);
        req.setPriceType(kind);
        req.setDeveloperPayload("engine");
        client.createPurchaseIntent(req).addOnSuccessListener(r -> {
                                            Status s = r.getStatus();
                                            if (s == null || !s.hasResolution()) {
                                                Pay.push("FAILED", id, "AppGallery gave no purchase window");
                                                return;
                                            }
                                            try {
                                                s.startResolutionForResult(a, PURCHASE);
                                            } catch (Exception e) {
                                                Pay.push("FAILED", id, e.toString());
                                            }
                                        })
            .addOnFailureListener(e -> {
                if (code(e) == OrderStatusCode.ORDER_PRODUCT_OWNED)
                    Pay.push("FAILED", id, "already owned and not consumed: pay.restore hands it back");
                else
                    Pay.push("FAILED", id, why(e));
            });
    }

    @Override
    public void activityResult(Activity a, int request, int result, Intent data) {
        if (request == SIGN_IN) {
            if (result == Activity.RESULT_OK)
                check(a);
            else
                Pay.push("UNAVAILABLE", "not signed in to a HUAWEI ID");
            return;
        }
        if (request != PURCHASE)
            return;
        if (data == null) {
            Pay.push("CANCELED", buying);
            return;
        }
        PurchaseResultInfo info = client.parsePurchaseResultInfoFromIntent(data);
        int code = info.getReturnCode();
        if (code == OrderStatusCode.ORDER_STATE_SUCCESS)
            report("BOUGHT", info.getInAppPurchaseData(), info.getInAppDataSignature());
        else if (code == OrderStatusCode.ORDER_STATE_CANCEL)
            Pay.push("CANCELED", buying);
        else if (code == OrderStatusCode.ORDER_PRODUCT_OWNED)
            Pay.push("FAILED", buying, "already owned and not consumed: pay.restore hands it back");
        else
            Pay.push("FAILED", buying, info.getErrMsg() + " (HUAWEI IAP's code " + code + ")");
    }

    // A purchase (InAppPurchaseData's JSON) to the game: paid (kind), or
    // not yet (PENDING when it was just bought).
    private void report(String kind, String json, String signature) {
        try {
            JSONObject d = new JSONObject(json);
            String id = d.optString("productId");
            if (d.optInt("purchaseState", 0) != 0) {
                if (kind.equals("BOUGHT"))
                    Pay.push("PENDING", id);
                return;
            }
            Pay.push(kind, id, d.optString("purchaseToken"), d.optString("orderId"), signature);
        } catch (Exception e) {
            Pay.push("FAILED", buying, "a purchase AppGallery sent can't be read: " + e);
        }
    }

    @Override
    public void finish(String token, boolean consume) {
        if (!consume)
            return; // (a non-consumable is owned for good once paid)
        ConsumeOwnedPurchaseReq req = new ConsumeOwnedPurchaseReq();
        req.setPurchaseToken(token);
        client.consumeOwnedPurchase(req);
    }

    @Override
    public void restore() {
        for (int kind : KINDS)
            owned(kind, null);
    }

    // What's paid and not consumed (consumables) or owned (the others), a
    // page at a time.
    private void owned(int kind, String page) {
        OwnedPurchasesReq req = new OwnedPurchasesReq();
        req.setPriceType(kind);
        req.setContinuationToken(page);
        client.obtainOwnedPurchases(req).addOnSuccessListener(r -> {
                                            List<String> list = r.getInAppPurchaseDataList(), signatures = r.getInAppSignature();
                                            if (list != null) {
                                                for (int i = 0; i < list.size(); i++)
                                                    report("OWNED", list.get(i), signatures != null && i < signatures.size() ? signatures.get(i) : "");
                                            }
                                            String next = r.getContinuationToken();
                                            if (next != null && !next.isEmpty())
                                                owned(kind, next);
                                        })
            .addOnFailureListener(e -> Pay.push("FAILED", "", "restore: " + why(e)));
    }

    private static int code(Exception e) {
        return e instanceof IapApiException ? ((IapApiException)e).getStatusCode() : -1;
    }

    private static String why(Exception e) {
        return e instanceof IapApiException ? e.getMessage() + " (HUAWEI IAP's code " + code(e) + ")" : e.toString();
    }
}
