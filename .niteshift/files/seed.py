from plane.db.models import Profile, User, Workspace, WorkspaceMember
from plane.license.models import Instance, InstanceAdmin


email = "niteshift@plane.local"
user, user_created = User.objects.get_or_create(
    email=email,
    defaults={
        "first_name": "Niteshift",
        "last_name": "Developer",
        "username": "niteshift-developer",
        "is_active": True,
        "is_email_verified": True,
    },
)
if user_created:
    user.set_unusable_password()
    user.save(update_fields=["password"])

profile, _ = Profile.objects.get_or_create(user=user)
workspace, _ = Workspace.objects.get_or_create(
    slug="niteshift",
    defaults={"name": "Niteshift", "owner": user},
)
WorkspaceMember.objects.get_or_create(workspace=workspace, member=user, defaults={"role": 20})

profile.is_onboarded = True
profile.last_workspace_id = workspace.id
profile.save(update_fields=["is_onboarded", "last_workspace_id", "updated_at"])

instance = Instance.objects.first()
if instance is None:
    raise RuntimeError("Plane instance registration did not complete")

InstanceAdmin.objects.get_or_create(instance=instance, user=user)
if not instance.is_setup_done or instance.instance_name != "Niteshift":
    instance.is_setup_done = True
    instance.instance_name = "Niteshift"
    instance.is_telemetry_enabled = False
    instance.save(update_fields=["is_setup_done", "instance_name", "is_telemetry_enabled", "updated_at"])
