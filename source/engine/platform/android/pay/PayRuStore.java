// RuStore Pay SDK 11: initialization is owned by the SDK's AndroidX provider.
// The game validates the receipt and grants the item before calling finish.
package engine;

import android.app.Activity;
import android.content.Intent;
import java.util.ArrayList;
import java.util.List;
import ru.rustore.sdk.pay.RuStorePayClient;
import ru.rustore.sdk.pay.model.AcknowledgementState;
import ru.rustore.sdk.pay.model.PreferredPurchaseType;
import ru.rustore.sdk.pay.model.ProductId;
import ru.rustore.sdk.pay.model.ProductPurchase;
import ru.rustore.sdk.pay.model.ProductPurchaseParams;
import ru.rustore.sdk.pay.model.ProductPurchaseStatus;
import ru.rustore.sdk.pay.model.ProductType;
import ru.rustore.sdk.pay.model.Purchase;
import ru.rustore.sdk.pay.model.PurchaseAvailabilityResult;
import ru.rustore.sdk.pay.model.PurchaseId;
import ru.rustore.sdk.pay.model.RuStorePaymentException;
import ru.rustore.sdk.pay.model.SdkTheme;

final class PayRuStore implements Pay.Store {
    private RuStorePayClient client;
    private boolean ready;
    private List<String> wanted;

    @Override
    public void start(Activity activity) {
        try {
            client = RuStorePayClient.Companion.getInstance();
            client.getIntentInteractor().proceedIntent(activity.getIntent(), SdkTheme.LIGHT);
            client.getPurchaseInteractor().getPurchaseAvailability().addOnSuccessListener(result -> {
                                                                        if (result instanceof PurchaseAvailabilityResult.Unavailable) {
                                                                            Pay.push("UNAVAILABLE", ((PurchaseAvailabilityResult.Unavailable)result).getCause());
                                                                            return;
                                                                        }
                                                                        ready = true;
                                                                        Pay.push("READY");
                                                                        if (wanted != null)
                                                                            products(wanted);
                                                                        wanted = null;
                                                                    })
                .addOnFailureListener(error -> Pay.push("UNAVAILABLE", error));
        } catch (Throwable error) {
            Pay.push("UNAVAILABLE", "RuStore Pay SDK: " + error);
        }
    }

    @Override
    public void products(List<String> ids) {
        if (!ready) {
            wanted = new ArrayList<>(ids);
            return;
        }
        if (ids.isEmpty())
            return;
        List<ProductId> products = new ArrayList<>();
        for (String id : ids)
            products.add(new ProductId(id));
        client.getProductInteractor().getProducts(products).addOnSuccessListener(items -> {
                                                               for (ru.rustore.sdk.pay.model.Product item : items) {
                                                                   // SDK prices are minor currency units (kopecks), engine prices micro-units.
                                                                   long micros = item.getPrice() == null ? 0 : (long)item.getPrice().getValue() * 10000L;
                                                                   Pay.push("PRODUCT", item.getProductId().getValue(), item.getTitle().getValue(),
                                                                            item.getAmountLabel().getValue(), micros, item.getCurrency().getValue(),
                                                                            item.getDescription() == null ? "" : item.getDescription().getValue());
                                                               }
                                                           })
            .addOnFailureListener(error -> Pay.push("FAILED", "", "products: " + error));
    }

    @Override
    public void buy(Activity activity, String id) {
        if (!ready) {
            Pay.push("FAILED", id, "RuStore Pay is not ready");
            return;
        }
        ProductPurchaseParams params = new ProductPurchaseParams(new ProductId(id), null, null, null, null, null);
        client.getPurchaseInteractor().purchase(params, PreferredPurchaseType.ONE_STEP, SdkTheme.LIGHT, null).addOnSuccessListener(result -> Pay.push("BOUGHT", result.getProductId().getValue(), result.getPurchaseId().getValue(), result.getInvoiceId().getValue(), "")).addOnFailureListener(error -> {
            if (error instanceof RuStorePaymentException.ProductPurchaseCancelled)
                Pay.push("CANCELED", id);
            else
                Pay.push("FAILED", id, error);
        });
    }

    @Override
    public void finish(String token, boolean consume) {
        if (client == null)
            return;
        // Acknowledgement records successful delivery; it runs only after the
        // engine's receipt verification and game transaction have completed.
        client.getPurchaseInteractor().updateAcknowledgementState(new PurchaseId(token),
                                                                  AcknowledgementState.ACKNOWLEDGED, null)
            .addOnFailureListener(error -> Pay.push("FAILED", "", "acknowledge: " + error));
    }

    @Override
    public void restore() {
        if (client == null)
            return;
        client.getPurchaseInteractor().getPurchases(null, null, null).addOnSuccessListener(items -> {
                                                                         for (Purchase purchase : items) {
                                                                             if (!(purchase instanceof ProductPurchase))
                                                                                 continue;
                                                                             ProductPurchase item = (ProductPurchase)purchase;
                                                                             if (item.getStatus() != ProductPurchaseStatus.CONFIRMED)
                                                                                 continue;
                                                                             if (item.getProductType() == ProductType.CONSUMABLE_PRODUCT &&
                                                                                 item.getAcknowledgementState() == AcknowledgementState.ACKNOWLEDGED)
                                                                                 continue;
                                                                             Pay.push("OWNED", item.getProductId().getValue(), item.getPurchaseId().getValue(),
                                                                                      item.getInvoiceId().getValue(), "");
                                                                         }
                                                                     })
            .addOnFailureListener(error -> Pay.push("FAILED", "", "restore: " + error));
    }

    @Override
    public void newIntent(Intent intent) {
        if (client != null && intent != null)
            client.getIntentInteractor().proceedIntent(intent, SdkTheme.LIGHT);
    }
}
