"use strict";

const { initializeApp } = require("firebase-admin/app");
const { getDatabase } = require("firebase-admin/database");
const { defineSecret } = require("firebase-functions/params");
const { HttpsError, onCall } = require("firebase-functions/v2/https");

initializeApp();

const openRouterKey = defineSecret("OPENROUTER_API_KEY");
const venues = new Set(["Park", "School", "College", "Home", "Library", "Café"]);
const ageLabels = new Map([
  ["child", "under 13"],
  ["teen", "13–17"],
  ["youngAdult", "18–24"],
  ["adult", "25+"],
]);

function readContext(data) {
  const { people, place, ages, variation } = data ?? {};
  if (!Number.isInteger(people) || people < 2 || people > 100 ||
      (place != null && !venues.has(place)) ||
      !Array.isArray(ages) || ages.length > ageLabels.size || ages.some(age => !ageLabels.has(age)) ||
      !Number.isSafeInteger(variation) || variation < 0) {
    throw new HttpsError("invalid-argument", "Invalid hangout context.");
  }

  return {
    people,
    place: place ?? "unknown",
    ages: Array.from(new Set(ages), age => ageLabels.get(age)).join(", ") || "unknown",
    approach: ["conversation", "observation", "creative challenge"][variation % 3],
  };
}

async function reserveRequest(uid) {
  const now = Date.now();
  const hour = Math.floor(now / 3600000);
  const result = await getDatabase().ref("hangoutIdeaQuota").child(uid).transaction(current => {
    const count = current?.hour === hour ? current.count : 0;
    if (count >= 20 || now - (current?.lastRequest ?? 0) < 5000) return undefined;
    return { hour, count: count + 1, lastRequest: now };
  });

  if (!result.committed) {
    throw new HttpsError("resource-exhausted", "Please wait before requesting another idea.");
  }
}

exports.hangoutIdea = onCall({
  region: "us-central1",
  timeoutSeconds: 12,
  maxInstances: 5,
  secrets: [openRouterKey],
}, async request => {
  if (!request.auth || request.auth.token.firebase?.sign_in_provider !== "google.com") {
    throw new HttpsError("unauthenticated", "Sign in to Yoopa to request an idea.");
  }

  const { people, place, ages, approach } = readContext(request.data);
  await reserveRequest(request.auth.uid);
  const prompt = [
    "Suggest one inclusive, phone-free activity people can do where they are in 5–15 minutes.",
    `Group size: ${people}. Place type: ${place}. Known age ranges: ${ages}. Other ages may be unknown.`,
    `If appropriate, use this approach: ${approach}.`,
    "Keep it suitable for all ages. Avoid purchases, risky dares, alcohol, private areas, and asking for personal information.",
    "Reply with just the activity in one or two short sentences.",
  ].join("\n");

  try {
    const response = await fetch("https://openrouter.ai/api/v1/chat/completions", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${openRouterKey.value()}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model: "meta-llama/llama-3.1-8b-instruct",
        messages: [{ role: "user", content: prompt }],
        provider: { data_collection: "deny", zdr: true },
        max_tokens: 90,
        temperature: 0.8,
      }),
      signal: AbortSignal.timeout(8000),
    });

    if (response.ok) {
      const result = await response.json();
      const content = result.choices?.[0]?.message?.content;
      const idea = typeof content === "string" ? content.trim() : "";
      if (idea && idea.length <= 500) return { idea };
    }
  } catch {
    // Yoopa shows its local idea if the provider is unreachable.
  }
  throw new HttpsError("unavailable", "Could not generate an idea right now.");
});
