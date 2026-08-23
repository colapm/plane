#!/usr/bin/env node
/**
 * Plane's development user for Niteshift sandboxes.
 *
 *   seed        Register the instance admin, finish onboarding and create a
 *               workspace, so a task opens on a real application screen.
 *               Run once from .niteshift/setup; safe to repeat.
 *   auth-state  Sign that user in and write the Playwright storage state the
 *               preview's `cookie-file` auth expects. Run by ns.
 *
 * Both talk to Django directly on :8000 rather than through the dev proxy: the
 * session cookie is host-only for `localhost`, so it is equally valid on the
 * proxy port the browser actually uses. These credentials are fixed
 * development values whose scope ends with the sandbox.
 */
import { writeFileSync } from "node:fs";

const BASE = process.env.PLANE_DEV_BASE_URL ?? "http://localhost:8000";
const EMAIL = process.env.PLANE_DEV_EMAIL ?? "dev@plane.test";
const PASSWORD = process.env.PLANE_DEV_PASSWORD ?? "Plane-Dev-Sandbox-2026";
const FIRST_NAME = "Plane";
const LAST_NAME = "Developer";
const COMPANY_NAME = "Plane Dev Sandbox";
const WORKSPACE_NAME = "Plane Dev";
const WORKSPACE_SLUG = "plane-dev";
// Django sets no Domain attribute, so every cookie is host-only for this host.
const DOMAIN = new URL(BASE).hostname;

/** Cookie jar: name -> Playwright storage-state cookie */
const jar = new Map();

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function parseSetCookie(header) {
  const [pair, ...attrs] = header.split(";");
  const eq = pair.indexOf("=");
  if (eq < 0) return null;
  const cookie = {
    name: pair.slice(0, eq).trim(),
    value: pair.slice(eq + 1).trim(),
    domain: DOMAIN,
    path: "/",
    expires: -1,
    httpOnly: false,
    secure: false,
    sameSite: "Lax",
  };
  for (const attr of attrs) {
    const idx = attr.indexOf("=");
    const key = (idx < 0 ? attr : attr.slice(0, idx)).trim().toLowerCase();
    const val = idx < 0 ? "" : attr.slice(idx + 1).trim();
    if (key === "path") cookie.path = val;
    else if (key === "httponly") cookie.httpOnly = true;
    else if (key === "secure") cookie.secure = true;
    else if (key === "samesite") cookie.sameSite = val === "None" ? "None" : val === "Strict" ? "Strict" : "Lax";
    else if (key === "expires") {
      const ts = Date.parse(val);
      if (!Number.isNaN(ts)) cookie.expires = Math.floor(ts / 1000);
    }
  }
  return cookie;
}

function store(response) {
  for (const header of response.headers.getSetCookie()) {
    const cookie = parseSetCookie(header);
    if (cookie) jar.set(cookie.name, cookie);
  }
  return response;
}

function cookieHeader() {
  return [...jar.values()].map((c) => `${c.name}=${c.value}`).join("; ");
}

async function request(path, init = {}) {
  const headers = { Referer: `${BASE}/`, ...init.headers };
  const cookies = cookieHeader();
  if (cookies) headers.Cookie = cookies;
  return store(await fetch(new URL(path, BASE), { redirect: "manual", ...init, headers }));
}

async function csrfToken() {
  const response = await request("/auth/get-csrf-token/");
  if (!response.ok) throw new Error(`GET /auth/get-csrf-token/ returned ${response.status}`);
  return (await response.json()).csrf_token;
}

/** Django's HTML endpoints answer with a redirect; failures ride in its query. */
async function postForm(path, fields) {
  const body = new URLSearchParams({ csrfmiddlewaretoken: await csrfToken(), ...fields });
  const response = await request(path, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body,
  });
  const location = response.headers.get("location");
  if (!location) throw new Error(`POST ${path} returned ${response.status} without a redirect`);
  return new URL(location, BASE).searchParams.get("error_code");
}

async function postJson(path, payload, method = "POST") {
  const response = await request(path, {
    method,
    headers: { "Content-Type": "application/json", "X-CSRFToken": jar.get("csrftoken")?.value ?? "" },
    body: JSON.stringify(payload),
  });
  if (!response.ok) throw new Error(`${method} ${path} returned ${response.status}: ${await response.text()}`);
  return response.json();
}

async function waitForApi(seconds) {
  const deadline = Date.now() + seconds * 1000;
  // Recursive rather than a polling loop so the file passes the repo's oxlint
  // no-await-in-loop rule; each attempt still runs strictly after the last.
  const attempt = async (lastError) => {
    if (Date.now() >= deadline) {
      throw new Error(`${BASE} did not answer within ${seconds}s (${lastError})`);
    }
    try {
      const response = await fetch(new URL("/api/instances/", BASE));
      if (response.ok) return response.json();
      return sleep(2000).then(() => attempt(`HTTP ${response.status}`));
    } catch (error) {
      return sleep(2000).then(() => attempt(error.message));
    }
  };
  return attempt("no attempt made");
}

async function signIn() {
  const errorCode = await postForm("/auth/sign-in/", { email: EMAIL, password: PASSWORD });
  if (errorCode) throw new Error(`sign-in for ${EMAIL} failed: ${errorCode}`);
  if (!jar.has("session-id")) throw new Error("sign-in returned no session cookie");
}

async function seed() {
  const instance = await waitForApi(600);

  if (!instance.instance?.is_setup_done) {
    // Registers the first user, makes it the instance admin and marks the
    // instance configured — the same call god-mode's setup screen makes.
    const errorCode = await postForm("/api/instances/admins/sign-up/", {
      email: EMAIL,
      password: PASSWORD,
      first_name: FIRST_NAME,
      last_name: LAST_NAME,
      company_name: COMPANY_NAME,
      is_telemetry_enabled: "False",
    });
    if (errorCode && !["ADMIN_ALREADY_EXIST", "ADMIN_USER_ALREADY_EXIST"].includes(errorCode)) {
      throw new Error(`instance admin sign-up failed: ${errorCode}`);
    }
    console.log(`Registered instance admin ${EMAIL}`);
  } else {
    console.log("Instance already configured");
  }

  await signIn();

  const workspaces = await (await request("/api/users/me/workspaces/")).json();
  if (Array.isArray(workspaces) && workspaces.length > 0) {
    console.log(`Workspace already present: ${workspaces.map((w) => w.slug).join(", ")}`);
  } else {
    await postJson("/api/workspaces/", {
      name: WORKSPACE_NAME,
      slug: WORKSPACE_SLUG,
      organization_size: "Just myself",
    });
    console.log(`Created workspace ${WORKSPACE_SLUG}`);
  }

  // Without this the app opens on the onboarding wizard instead of the workspace.
  await postJson("/api/users/me/onboard/", { is_onboarded: true }, "PATCH");
  console.log("Development user ready");
}

async function authState() {
  const target = process.env.NITESHIFT_AUTH_STATE_FILE;
  if (!target) throw new Error("NITESHIFT_AUTH_STATE_FILE is not set");

  await waitForApi(180);
  await signIn();

  const state = { cookies: [...jar.values()], origins: [] };
  writeFileSync(target, JSON.stringify(state, null, 2));
  console.log(`Wrote ${state.cookies.length} cookies for ${EMAIL} to ${target}`);
}

const command = process.argv[2];
if (command === "seed") await seed();
else if (command === "auth-state") await authState();
else {
  console.error(`usage: ${process.argv[1]} <seed|auth-state>`);
  process.exit(2);
}
