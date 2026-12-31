#include "identity.h"

#include <gio/gio.h>

// Los instala el paquete .deb. Quitar la política exige ser administrador, así
// que su ausencia sólo significa que la app se ejecuta sin instalar.
static const char kPolicyFile[] =
    "/usr/share/polkit-1/actions/com.eliomartinezb.punoyletra.policy";
static const char kAction[] = "com.eliomartinezb.punoyletra.unlock";
static const guint32 kAllowUserInteraction = 1;

// Resultados: ok, cancelled, failed, noAgent, notInstalled.
static void respond(FlMethodCall* call, const char* result) {
  g_autoptr(FlValue) value = fl_value_new_string(result);
  g_autoptr(GError) error = nullptr;
  if (!fl_method_call_respond_success(call, value, &error)) {
    g_warning("identity: %s", error->message);
  }
}

static void check_done(GObject* source, GAsyncResult* async, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply =
      g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), async, &error);
  if (reply == nullptr) {
    g_warning("polkit: %s", error->message);
    respond(call, "failed");
    return;
  }

  gboolean authorized = FALSE;
  gboolean challenge = FALSE;
  g_autoptr(GVariant) details = nullptr;
  g_variant_get(reply, "((bb@a{ss}))", &authorized, &challenge, &details);
  const gchar* dismissed = nullptr;
  if (authorized) {
    respond(call, "ok");
  } else if (g_variant_lookup(details, "polkit.dismissed", "&s", &dismissed)) {
    respond(call, "cancelled");
  } else {
    // Si aún se puede autorizar, es que nadie pudo mostrar el aviso.
    respond(call, challenge ? "noAgent" : "failed");
  }
}

static void bus_ready(GObject* source, GAsyncResult* async, gpointer data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(data);
  g_autoptr(GError) error = nullptr;
  g_autoptr(GDBusConnection) bus = g_bus_get_finish(async, &error);
  if (bus == nullptr) {
    g_warning("D-Bus: %s", error->message);
    respond(call, "failed");
    return;
  }

  GVariantBuilder subject;
  g_variant_builder_init(&subject, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(
      &subject, "{sv}", "name",
      g_variant_new_string(g_dbus_connection_get_unique_name(bus)));
  g_dbus_connection_call(
      bus, "org.freedesktop.PolicyKit1",
      "/org/freedesktop/PolicyKit1/Authority",
      "org.freedesktop.PolicyKit1.Authority", "CheckAuthorization",
      g_variant_new("((sa{sv})sa{ss}us)", "system-bus-name", &subject, kAction,
                    nullptr, kAllowUserInteraction, ""),
      G_VARIANT_TYPE("((bba{ss}))"), G_DBUS_CALL_FLAGS_NONE,
      G_MAXINT,  // Sin límite: el usuario puede tardar en escribir.
      nullptr, check_done, g_object_ref(call));
}

static void method_call_cb(FlMethodChannel* channel, FlMethodCall* call,
                           gpointer user_data) {
  if (g_strcmp0(fl_method_call_get_name(call), "authenticate") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  if (!g_file_test(kPolicyFile, G_FILE_TEST_EXISTS)) {
    respond(call, "notInstalled");
    return;
  }
  g_bus_get(G_BUS_TYPE_SYSTEM, nullptr, bus_ready, g_object_ref(call));
}

void identity_register(FlBinaryMessenger* messenger) {
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  // Vive tanto como la app.
  static FlMethodChannel* channel = fl_method_channel_new(
      messenger, "com.eliomartinezb.punoyletra/identity", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(channel, method_call_cb, nullptr,
                                            nullptr);
}
