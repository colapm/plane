from django.conf import settings
from django.contrib.auth import BACKEND_SESSION_KEY, HASH_SESSION_KEY, SESSION_KEY
from importlib import import_module

from plane.db.models import User


user = User.objects.get(email="niteshift@plane.local")
SessionStore = import_module(settings.SESSION_ENGINE).SessionStore
session = SessionStore()
session[SESSION_KEY] = str(user.pk)
session[BACKEND_SESSION_KEY] = "django.contrib.auth.backends.ModelBackend"
session[HASH_SESSION_KEY] = user.get_session_auth_hash()
session["device_info"] = {
    "user_agent": "Niteshift preview",
    "ip_address": "127.0.0.1",
    "domain": "http://localhost:3000",
}
session.set_expiry(settings.SESSION_COOKIE_AGE)
session.save()
print(session.session_key)
