package engine;

import com.android.billingclient.api.BillingClient.BillingResponseCode;
import java.util.ArrayList;
import java.util.List;

/** Run with -ea and the pinned billing SDK's classes.jar. No store or Android context is opened. */
public final class GoogleDeliveryTest {
    private static final class Shop extends PayGoogle.Delivery {
        final List<Runnable> deadlines = new ArrayList<>();
        final List<Runnable> retries = new ArrayList<>();
        final List<Long> delays = new ArrayList<>();
        final List<Result> callbacks = new ArrayList<>();
        boolean unavailable;
        int failures;

        @Override
        void submit(String token, boolean consume, Result result) {
            callbacks.add(result);
            if (unavailable)
                throw new IllegalStateException();
        }

        @Override
        void later(Runnable task, long delay) {
            if (delay == 30000L) {
                deadlines.add(task);
            } else {
                delays.add(delay);
                retries.add(task);
            }
        }

        @Override
        void failed(boolean consume, int code) {
            assert code != BillingResponseCode.OK;
            failures++;
        }
    }

    public static void main(String[] args) {
        Shop shop = new Shop();
        shop.finish("one", true);
        shop.finish("one", true);
        assert shop.callbacks.size() == 1;
        shop.callbacks.get(0).done(BillingResponseCode.NETWORK_ERROR);
        shop.finish("one", true);
        assert shop.delays.get(0) == 1000L && shop.callbacks.size() == 1;
        shop.retries.remove(0).run();
        shop.callbacks.get(1).done(BillingResponseCode.OK);
        for (Runnable deadline : shop.deadlines)
            deadline.run();
        assert shop.retries.isEmpty() && shop.failures == 0;

        // An old callback cannot complete a new purchase or suppress a retry.
        Shop late = new Shop();
        late.finish("one", true);
        late.deadlines.get(0).run();
        late.callbacks.get(0).done(BillingResponseCode.OK);
        late.retries.remove(0).run();
        late.callbacks.get(0).done(BillingResponseCode.DEVELOPER_ERROR);
        late.callbacks.get(1).done(BillingResponseCode.ITEM_NOT_OWNED);
        assert late.callbacks.size() == 2 && late.failures == 0 && late.retries.isEmpty();
        late.finish("one", true);
        late.callbacks.get(2).done(BillingResponseCode.DEVELOPER_ERROR);
        assert late.failures == 1 && late.retries.isEmpty();

        Shop retry = new Shop();
        retry.unavailable = true;
        retry.finish("two", true);
        for (int i = 0; i < 5; i++) {
            assert retry.delays.get(i) == (1000L << i);
            retry.retries.remove(0).run();
        }
        assert retry.retries.isEmpty() && retry.failures == 1 && retry.callbacks.size() == 6;
        retry.unavailable = false;
        retry.finish("two", true);
        retry.callbacks.get(6).done(BillingResponseCode.OK);

        Shop permanent = new Shop();
        permanent.acknowledged("old");
        permanent.finish("old", false);
        assert permanent.callbacks.isEmpty();
        permanent.finish("new", false);
        permanent.callbacks.get(0).done(BillingResponseCode.SERVICE_DISCONNECTED);
        permanent.retries.remove(0).run();
        permanent.callbacks.get(1).done(BillingResponseCode.OK);
        permanent.finish("new", false);
        assert permanent.callbacks.size() == 2 && permanent.failures == 0;
        System.out.println("Google Play delivery retries, duplicate, replay, deadline and late reply passed");
    }
}
