import { OTLPTraceExporter } from "@opentelemetry/exporter-trace-otlp-http";
import { registerInstrumentations } from "@opentelemetry/instrumentation";
import { FetchInstrumentation } from "@opentelemetry/instrumentation-fetch";
import { XMLHttpRequestInstrumentation } from "@opentelemetry/instrumentation-xml-http-request";
import { Resource } from "@opentelemetry/resources";
import { BatchSpanProcessor } from "@opentelemetry/sdk-trace-base";
import { WebTracerProvider } from "@opentelemetry/sdk-trace-web";
import {
  ATTR_SERVICE_NAME,
  ATTR_SERVICE_VERSION,
} from "@opentelemetry/semantic-conventions";

let provider = null;

/** Start browser tracing once. Bundled as `window.StoreTelemetry.start()`. */
export function start() {
  if (provider) return provider;

  provider = new WebTracerProvider({
    resource: new Resource({
      [ATTR_SERVICE_NAME]: "store-catalog-web",
      [ATTR_SERVICE_VERSION]: "1.1.0",
    }),
  });

  provider.addSpanProcessor(
    new BatchSpanProcessor(
      new OTLPTraceExporter({
        // Same origin route created by the OTLP Ingress. It is intentionally
        // outside the authenticated storefront router.
        url: `${window.location.origin}/otlp/v1/traces`,
      }),
    ),
  );
  provider.register();

  registerInstrumentations({
    instrumentations: [
      new FetchInstrumentation({
        propagateTraceHeaderCorsUrls: [/.*/],
        clearTimingResources: true,
      }),
      new XMLHttpRequestInstrumentation({
        propagateTraceHeaderCorsUrls: [/.*/],
      }),
    ],
  });

  return provider;
}
