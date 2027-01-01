// Google Play purchases selected by [stores].android = "google".
// The builder resolves the pinned Billing 8.x SDK and its dependencies. One-time
// products. A purchase is acknowledged (owned for good) or consumed (bought
// again) when the game finishes it; one left unacknowledged for 3 days is
// refunded by Google.
package engine;

import android.app.Activity;
import android.os.Handler;
import android.os.Looper;
import com.android.billingclient.api.AcknowledgePurchaseParams;
import com.android.billingclient.api.BillingClient;
import com.android.billingclient.api.BillingClientStateListener;
import com.android.billingclient.api.BillingFlowParams;
import com.android.billingclient.api.BillingResult;
import com.android.billingclient.api.ConsumeParams;
import com.android.billingclient.api.PendingPurchasesParams;
import com.android.billingclient.api.ProductDetails;
import com.android.billingclient.api.Purchase;
import com.android.billingclient.api.PurchasesUpdatedListener;
import com.android.billingclient.api.QueryProductDetailsParams;
import com.android.billingclient.api.QueryPurchasesParams;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

final class PayGoogle implements Pay.GoogleStore, PurchasesUpdatedListener {
    private static final int OK = BillingClient.BillingResponseCode.OK;
    private BillingClient client;
    private boolean ready;
    private List<String> want; // products asked for before it connected
    private String buying = ""; // the product whose window is open
    private final Map<String, ProductDetails> details = new HashMap<>();

    @Override
    public void start(Activity a) {
        client = BillingClient.newBuilder(a.getApplicationContext())
                     .setListener(this)
                     .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
                     .enableAutoServiceReconnection()
                     .build();
        client.startConnection(new BillingClientStateListener() {
            @Override
            public void onBillingSetupFinished(BillingResult r) {
                if (r.getResponseCode() != OK) {
                    Pay.push("UNAVAILABLE", why(r));
                    return;
                }
                ready = true;
                Pay.push("READY");
                if (want != null)
                    products(want);
                want = null;
            }
            // (reconnected by itself at the next call: enableAutoServiceReconnection)
            @Override
            public void onBillingServiceDisconnected() {
            }
        });
    }

    @Override
    public void products(List<String> ids) {
        if (!ready) {
            want = ids;
            return;
        }
        List<QueryProductDetailsParams.Product> list = new ArrayList<>();
        for (String id : ids) {
            list.add(QueryProductDetailsParams.Product.newBuilder().setProductId(id).setProductType(BillingClient.ProductType.INAPP).build());
        }
        if (list.isEmpty())
            return;
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder().setProductList(list).build(), (r, result) -> {
            if (r.getResponseCode() != OK) {
                Pay.push("FAILED", "", "products: " + why(r));
                return;
            }
            for (ProductDetails d : result.getProductDetailsList()) {
                details.put(d.getProductId(), d);
                ProductDetails.OneTimePurchaseOfferDetails o = d.getOneTimePurchaseOfferDetails();
                Pay.push("PRODUCT", d.getProductId(), d.getName(), o != null ? o.getFormattedPrice() : "",
                         o != null ? o.getPriceAmountMicros() : 0, o != null ? o.getPriceCurrencyCode() : "", d.getDescription());
            }
        });
    }

    @Override
    public void buy(Activity a, String id) {
        launchPurchase(a, id, null);
    }

    @Override
    public void buyFor(Activity a, String id, String account) {
        launchPurchase(a, id, account);
    }

    private void launchPurchase(Activity a, String id, String account) {
        ProductDetails d = details.get(id);
        if (d == null) {
            Pay.push("FAILED", id, "not known to Google Play (yet): pay.products first, and the id as in Play Console");
            return;
        }
        buying = id;
        BillingFlowParams.Builder params = BillingFlowParams.newBuilder()
                                               .setProductDetailsParamsList(Collections.singletonList(BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(d).build()));
        if (account != null)
            params.setObfuscatedAccountId(account);
        BillingResult r = client.launchBillingFlow(a, params.build());
        if (r.getResponseCode() != OK) {
            Pay.push("FAILED", id, why(r));
            if (r.getResponseCode() == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED)
                restore();
        }
    }

    // The purchase window's outcome, and purchases finished elsewhere
    // (a pending one paid) while the game runs.
    @Override
    public void onPurchasesUpdated(BillingResult r, List<Purchase> purchases) {
        int code = r.getResponseCode();
        if (code == OK && purchases != null) {
            for (Purchase p : purchases)
                report("BOUGHT", p);
        } else if (code == BillingClient.BillingResponseCode.USER_CANCELED) {
            Pay.push("CANCELED", buying);
        } else if (code == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED) {
            Pay.push("FAILED", buying, "already owned: checking unfinished purchases");
            restore();
        } else {
            Pay.push("FAILED", buying, why(r));
        }
    }

    private void report(String kind, Purchase p) {
        String id = p.getProducts().isEmpty() ? "" : p.getProducts().get(0);
        int state = p.getPurchaseState();
        if (state == Purchase.PurchaseState.PENDING) {
            if (kind.equals("BOUGHT"))
                Pay.push("PENDING", id);
            return;
        }
        if (state != Purchase.PurchaseState.PURCHASED)
            return;
        if (p.isAcknowledged())
            delivery.acknowledged(p.getPurchaseToken());
        Pay.push(kind, id, p.getPurchaseToken(), p.getOrderId(), p.getSignature());
    }

    // The ledger commits first. Delivery can be replayed after an interrupted
    // consume/acknowledge, even by a restored receipt on the next launch.
    // Keep a single chain per token. The deadline covers a lost callback.
    static abstract class Delivery {
        interface Result {
            void done(int code);
        }

        abstract void submit(String token, boolean consume, Result callback);
        abstract void later(Runnable task, long millis);
        abstract void failed(boolean consume, int code);

        private final Set<String> acknowledged = new HashSet<>();
        private final Map<String, Object> pending = new HashMap<>();

        void acknowledged(String token) {
            acknowledged.add(token);
        }

        void finish(String token, boolean consume) {
            if (pending.containsKey(token) || (!consume && acknowledged.contains(token)))
                return;
            attempt(token, consume, 0);
        }

        private void attempt(String token, boolean consume, int retry) {
            Object round = new Object();
            pending.put(token, round);
            Result result = code -> {
                if (pending.get(token) != round)
                    return;
                if (code == OK || code == BillingClient.BillingResponseCode.ITEM_NOT_OWNED) {
                    pending.remove(token);
                    if (!consume && code == OK)
                        acknowledged.add(token);
                    else
                        acknowledged.remove(token);
                } else if (retry < 5 && transientError(code)) {
                    // Ignore any late answer for this attempt, even in the
                    // interval between timeout and the next submission.
                    Object queued = new Object();
                    pending.put(token, queued);
                    later(() -> {
                        if (pending.get(token) == queued)
                            attempt(token, consume, retry + 1);
                    }, 1000L << retry);
                } else {
                    pending.remove(token);
                    failed(consume, code);
                }
            };
            later(() -> result.done(BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE), 30000L);
            try {
                submit(token, consume, result);
            } catch (RuntimeException unavailable) {
                result.done(BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE);
            }
        }

        private static boolean transientError(int code) {
            switch (code) {
                case BillingClient.BillingResponseCode.SERVICE_DISCONNECTED:
                case BillingClient.BillingResponseCode.SERVICE_UNAVAILABLE:
                case BillingClient.BillingResponseCode.ERROR:
                case BillingClient.BillingResponseCode.NETWORK_ERROR:
                    return true;
                default:
                    return false;
            }
        }
    }

    private final Handler main = new Handler(Looper.getMainLooper());
    private final Delivery delivery = new Delivery() {
        @Override
        void submit(String token, boolean consume, Result result) {
            if (consume) {
                client.consumeAsync(ConsumeParams.newBuilder().setPurchaseToken(token).build(),
                        (r, t) -> main.post(() -> result.done(r.getResponseCode())));
            } else {
                client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build(),
                        r -> main.post(() -> result.done(r.getResponseCode())));
            }
        }

        @Override
        void later(Runnable task, long millis) {
            main.postDelayed(task, millis);
        }

        @Override
        void failed(boolean consume, int code) {
            // Never pass the SDK message or the receipt to the app log.
            Pay.push("FAILED", "", (consume ? "consume: " : "acknowledge: ") + code);
        }
    };

    @Override
    public void finish(String token, boolean consume) {
        delivery.finish(token, consume);
    }

    @Override
    public void restore() {
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build(), (r, list) -> {
            if (r.getResponseCode() != OK) {
                Pay.push("FAILED", "", "restore: " + r.getResponseCode());
                return;
            }
            for (Purchase p : list)
                report("OWNED", p);
        });
    }

    private static String why(BillingResult r) {
        return r.getDebugMessage() + " (Google Play's code " + r.getResponseCode() + ")";
    }
}
