const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");
const axios = require("axios");
const crypto = require("crypto");

admin.initializeApp();

const ADMIN_EMAIL = "ramyanwer48@gmail.com";

const ON_DEMAND_COLLECTIONS = {
  settings: "on_demand_settings",
  mainConfigDoc: "main_config",
  suppliers: "on_demand_suppliers",
  runners: "on_demand_runners",
  products: "on_demand_products",
  staging: "on_demand_staging",
  orders: "on_demand_orders",
  ledger: "on_demand_ledger",
};

const ON_DEMAND_TAXONOMY_TEXT = `
Main Categories -> [Sub Categories]:
Computers & Systems -> [Desktops, Laptops, Servers & Workstations]
PC Components -> [Processors / CPUs, Motherboards, Memory / RAM, Storage / HDD / SSD / NVMe, Graphics Cards / GPUs, Power Supplies / PSU, Computer Cases, Cooling Systems]
Displays & Monitors -> [Standard Monitors, Gaming Monitors]
Peripherals & Accessories -> [Keyboards, Mice & Pointers, Headsets & Audio, Webcams, Mousepads & Stands]
Cables & Adapters -> [Video Cables, Data Cables, Power Cables, Adapters & Hubs]
Laptop Specific Parts -> [Laptop Chargers, Laptop Batteries, Laptop Screens]
Mobile Accessories -> [Mobile Chargers, Screen Protectors, Mobile Cases, Power Banks]
Networking -> [Routers & Switches, Network Cables]
Micro-Components & Maintenance -> [Sockets & Connectors, ICs & Chips, Jumpers & Screws, Thermal Paste & Cleaning]
Security & Satellite -> [CCTV Cameras, DVR / NVR Recorders, Satellite Receivers, Dishes & LNBs]
`;

// =======================================================
// دوال الأمان والتحقق المركزية (لا تعتمد على users/{uid}.role)
// =======================================================

function requireSignedIn(request) {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError("unauthenticated", "يجب تسجيل الدخول أولاً.");
  }
  return request.auth;
}

async function requireAdminOrScreens(request, allowedScreens = []) {
  const auth = requireSignedIn(request);
  const rawEmail = (auth.token?.email || "").toString().trim();
  const normalizedEmail = rawEmail.toLowerCase();

  if (normalizedEmail === ADMIN_EMAIL) {
    return { uid: auth.uid, email: normalizedEmail, isAdmin: true };
  }

  if (!rawEmail) {
    throw new HttpsError("permission-denied", "غير مصرح لك بتنفيذ هذا الإجراء.");
  }

  const db = admin.firestore();
  let roleSnap = await db.collection("staff_roles").doc(rawEmail).get();
  if (!roleSnap.exists && normalizedEmail !== rawEmail) {
    roleSnap = await db.collection("staff_roles").doc(normalizedEmail).get();
  }

  if (!roleSnap.exists) {
    throw new HttpsError("permission-denied", "غير مصرح لك بتنفيذ هذا الإجراء.");
  }

  const roleData = roleSnap.data() || {};
  if (roleData.isAdmin === true) {
    return { uid: auth.uid, email: normalizedEmail, isAdmin: true };
  }

  const staffScreens = Array.isArray(roleData.allowedScreens)
    ? roleData.allowedScreens
    : [];

  if (
    allowedScreens.length > 0 &&
    allowedScreens.some((screen) => staffScreens.includes(screen))
  ) {
    return { uid: auth.uid, email: normalizedEmail, isAdmin: false };
  }

  throw new HttpsError("permission-denied", "ليس لديك صلاحية كافية لتنفيذ هذا الإجراء.");
}

function timingSafeEquals(a, b) {
  const bufA = Buffer.from((a || "").toString(), "utf8");
  const bufB = Buffer.from((b || "").toString(), "utf8");
  if (bufA.length === 0 || bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function escapeHtml(value) {
  return (value ?? "")
    .toString()
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function normalizeArabicDigits(str) {
  return (str || "")
    .toString()
    .replace(/[٠-٩]/g, (d) => "٠١٢٣٤٥٦٧٨٩".indexOf(d))
    .replace(/[۰-۹]/g, (d) => "۰۱۲۳۴۵۶۷۸۹".indexOf(d));
}

function parseCleanPrice(raw) {
  if (typeof raw === "number") {
    return Number.isFinite(raw) && raw > 0 ? odRoundMoney(raw) : 0;
  }
  const normalized = normalizeArabicDigits(raw).replace(/[,،\s]/g, "");
  const match = /(\d+(?:\.\d{1,2})?)/.exec(normalized);
  if (!match) return 0;
  const val = Number(match[1]);
  return Number.isFinite(val) && val > 0 ? odRoundMoney(val) : 0;
}

function extractJsonSafely(rawText) {
  const cleaned = (rawText || "")
    .toString()
    .replace(/```(?:json)?/gi, "")
    .replace(/```/g, "")
    .trim();

  try {
    return JSON.parse(cleaned);
  } catch (_) {
    const startObj = cleaned.indexOf("{");
    const endObj = cleaned.lastIndexOf("}");
    if (startObj !== -1 && endObj > startObj) {
      return JSON.parse(cleaned.slice(startObj, endObj + 1));
    }
    const startArr = cleaned.indexOf("[");
    const endArr = cleaned.lastIndexOf("]");
    if (startArr !== -1 && endArr > startArr) {
      return JSON.parse(cleaned.slice(startArr, endArr + 1));
    }
    throw new Error("استجابة الذكاء الاصطناعي ليست JSON صالحاً");
  }
}

// =======================================================
// دوال التوريد والحسابات المساعدة
// =======================================================

function odRoundMoney(val) {
  const n = Number(val);
  if (!Number.isFinite(n)) return 0;
  return Math.round(n * 100) / 100;
}

function odNormalizeKey(brand, model) {
  return `${(brand || "").toString().trim().toLowerCase()}|${(model || "").toString().trim().toLowerCase()}`
    .replace(/[^a-z0-9\u0600-\u06ff|]+/g, "")
    .trim();
}

function odComputeHash(input) {
  const norm = (input || "").toString().trim().toLowerCase().replace(/\s+/g, " ");
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b1;
  for (let i = 0; i < norm.length; i++) {
    const code = norm.charCodeAt(i);
    h1 ^= code;
    h1 = Math.imul(h1, 0x01000193) >>> 0;
    h2 ^= code + i;
    h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
  }
  return `${h1.toString(16).padStart(8, "0")}${h2.toString(16).padStart(8, "0")}`;
}

function odCalculateSelling(wholesale, config, supplierCustomPercent = null, supplierCustomFloorEgp = null) {
  const w = Number(wholesale || 0);
  if (w <= 0) return 0;

  const tiers =
    Array.isArray(config?.pricingTiers) && config.pricingTiers.length > 0
      ? [...config.pricingTiers].sort(
          (a, b) => Number(a.minWholesale || 0) - Number(b.minWholesale || 0)
        )
      : [
          { minWholesale: 0, maxWholesale: 500, profitPercent: 20, minProfitFloorEgp: 50, roundingStepEgp: 5 },
          { minWholesale: 500, maxWholesale: 2500, profitPercent: 14, minProfitFloorEgp: 80, roundingStepEgp: 5 },
          { minWholesale: 2500, maxWholesale: null, profitPercent: 10, minProfitFloorEgp: 150, roundingStepEgp: 10 },
        ];

  let chosen = tiers[tiers.length - 1];
  for (const t of tiers) {
    const minW = Number(t.minWholesale || 0);
    const maxW =
      t.maxWholesale === null || t.maxWholesale === undefined
        ? Infinity
        : Number(t.maxWholesale);
    if (w >= minW && w <= maxW) {
      chosen = t;
      break;
    }
  }

  const effectivePercent =
    supplierCustomPercent !== null &&
    supplierCustomPercent !== undefined &&
    Number(supplierCustomPercent) > 0
      ? Number(supplierCustomPercent)
      : Number(chosen.profitPercent || 12);

  const effectiveFloor =
    supplierCustomFloorEgp !== null &&
    supplierCustomFloorEgp !== undefined &&
    Number(supplierCustomFloorEgp) > 0
      ? Number(supplierCustomFloorEgp)
      : Number(chosen.minProfitFloorEgp || 50);

  const pctProfit = w * (effectivePercent / 100);
  const profit = Math.max(pctProfit, effectiveFloor);
  const rawSell = w + profit;
  const step = Number(chosen.roundingStepEgp || 5);
  if (step > 0) {
    return odRoundMoney(Math.ceil(rawSell / step) * step);
  }
  return odRoundMoney(rawSell);
}

function pickBestOffer(offers) {
  const active = (Array.isArray(offers) ? offers : []).filter(
    (o) =>
      o &&
      o.isAvailable !== false &&
      o.isSupplierActive !== false &&
      Number(o.wholesalePrice || 0) > 0
  );
  if (active.length === 0) return null;
  active.sort((a, b) => {
    const diff = Number(a.wholesalePrice || 0) - Number(b.wholesalePrice || 0);
    if (diff !== 0) return diff;
    return Number(b.supplierReliabilityScore || 85) - Number(a.supplierReliabilityScore || 85);
  });
  return active[0];
}

function getTelegramToken() {
  return (process.env.TELEGRAM_BOT_TOKEN || "").trim();
}

async function sendTelegramMessage(chatId, text, replyMarkup = null) {
  const token = getTelegramToken();
  if (!token || !chatId) return false;
  const payload = {
    chat_id: chatId.toString().trim(),
    text,
    parse_mode: "HTML",
  };
  if (replyMarkup) payload.reply_markup = replyMarkup;
  await axios.post(`https://api.telegram.org/bot${token}/sendMessage`, payload, {
    timeout: 15000,
  });
  return true;
}

async function sendTelegramPhoto(chatId, photoFileId, caption, replyMarkup = null) {
  const token = getTelegramToken();
  if (!token || !chatId || !photoFileId) return false;
  const payload = {
    chat_id: chatId.toString().trim(),
    photo: photoFileId,
    caption: (caption || "").toString().slice(0, 1020),
    parse_mode: "HTML",
  };
  if (replyMarkup) payload.reply_markup = replyMarkup;
  await axios.post(`https://api.telegram.org/bot${token}/sendPhoto`, payload, {
    timeout: 20000,
  });
  return true;
}

async function clearTelegramInlineKeyboard(chatId, messageId) {
  const token = getTelegramToken();
  if (!token || !chatId || !messageId) return;
  await axios
    .post(
      `https://api.telegram.org/bot${token}/editMessageReplyMarkup`,
      {
        chat_id: chatId,
        message_id: messageId,
        reply_markup: { inline_keyboard: [] },
      },
      { timeout: 10000 }
    )
    .catch(() => {});
}

async function isStagingHashActive(db, messageHash) {
  if (!messageHash) return false;
  const snap = await db
    .collection(ON_DEMAND_COLLECTIONS.staging)
    .where("messageHash", "==", messageHash)
    .limit(3)
    .get();
  return snap.docs.some((doc) => (doc.data()?.status || "") !== "rejected");
}

function normalizeParsedCatalogItem(raw) {
  if (!raw || typeof raw !== "object") return null;
  const suggestions = Array.isArray(raw.nameSuggestions)
    ? raw.nameSuggestions.map((s) => (s || "").toString().trim()).filter(Boolean).slice(0, 3)
    : [];
  const nameAr = (raw.nameAr || raw.name || suggestions[0] || "").toString().trim();
  const nameEn = (raw.nameEn || raw.name || suggestions[0] || nameAr).toString().trim();
  const primaryName = suggestions[0] || nameAr || nameEn;
  if (!primaryName) return null;

  const price = parseCleanPrice(raw.extractedWholesalePrice ?? raw.wholesalePrice ?? raw.price ?? 0);
  const rawConf = Number(raw.confidence);
  const confidence = Number.isFinite(rawConf)
    ? Math.max(0, Math.min(1, rawConf))
    : 0.85;

  return {
    nameSuggestions: suggestions.length > 0 ? suggestions : [primaryName],
    nameAr: nameAr || primaryName,
    nameEn: nameEn || primaryName,
    brand: (raw.brand || "").toString().trim(),
    modelNumber: (raw.modelNumber || raw.model || "").toString().trim(),
    extractedWholesalePrice: price,
    mainCategory: (raw.mainCategory || raw.category || "Uncategorized").toString().trim() || "Uncategorized",
    subCategory: (raw.subCategory || "Uncategorized").toString().trim() || "Uncategorized",
    confidence,
  };
}

async function analyzeCatalogImageWithGemini({
  base64Image = "",
  base64Images = [],
  rawCaption = "",
  supplierName = "",
  apiKey,
}) {
  const imagesList =
    Array.isArray(base64Images) && base64Images.length > 0
      ? base64Images.map((s) => (s || "").toString().trim()).filter(Boolean)
      : base64Image && base64Image.toString().trim()
      ? [base64Image.toString().trim()]
      : [];

  if (imagesList.length === 0) {
    throw new Error("لا توجد صور صالحة للتحليل");
  }

  const isMultiAngle = imagesList.length > 1;

  const systemInstruction = `
You are an expert e-commerce catalog parser for RAMY STORE (computer hardware, laptops, electronics, mobile accessories, networking, security & satellite).
${
  isMultiAngle
    ? `CRITICAL MULTI-ANGLE RULE: All ${imagesList.length} attached photos belong to the EXACT SAME single product photographed from different angles (front, back, bottom label, specs sticker, box, or price tag). Combine clues from EVERY photo (for example: exact model number from the back label + processor/specs from the front + wholesale price from any sticker) into ONE single unified product record.`
    : "Analyze the supplier catalog photo and caption carefully."
}
Extract:
- 3 concise, clear product name suggestions in "nameSuggestions" (first suggestion best overall, combining brand + exact model + key spec if visible).
- "nameAr" and "nameEn".
- "brand" and "modelNumber" if visible in ANY photo.
- "extractedWholesalePrice" (number in EGP, 0 if not shown).
- "mainCategory" and "subCategory" strictly from this taxonomy:
${ON_DEMAND_TAXONOMY_TEXT}
If unsure, use "Uncategorized" for both.
- "confidence" (between 0.0 and 1.0).

Return ONLY valid JSON:
{
  "nameSuggestions": ["Suggestion 1", "Suggestion 2", "Suggestion 3"],
  "nameAr": "",
  "nameEn": "",
  "brand": "",
  "modelNumber": "",
  "extractedWholesalePrice": 0,
  "mainCategory": "Uncategorized",
  "subCategory": "Uncategorized",
  "confidence": 0.85
}
  `;

  const contentParts = [
    {
      text: isMultiAngle
        ? `Supplier: ${supplierName || "Unknown"}. Caption: ${rawCaption || "None"}. Combine all ${imagesList.length} photos of this single product and return ONE unified JSON object only.`
        : `Supplier: ${supplierName || "Unknown"}. Caption: ${rawCaption || "None"}. Extract structured product data as JSON only.`,
    },
    ...imagesList.map((b64) => ({
      inlineData: {
        mimeType: "image/jpeg",
        data: b64,
      },
    })),
  ];

  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;
  const res = await axios.post(
    url,
    {
      systemInstruction: { parts: [{ text: systemInstruction }] },
      contents: [{ parts: contentParts }],
    },
    { headers: { "Content-Type": "application/json" }, timeout: 60000 }
  );

  const text = res.data?.candidates?.[0]?.content?.parts?.[0]?.text || "";
  const parsed = extractJsonSafely(text);
  const normalized = normalizeParsedCatalogItem(parsed);
  if (!normalized) {
    throw new Error("تعذر استخراج بيانات المنتج من الصورة");
  }
  return normalized;
}

// =======================================================
// محلل كتالوجات PDF الشامل بالذكاء الاصطناعي (يستخرج كل الأصناف من كل الصفحات)
// =======================================================
async function analyzeCatalogPdfWithGemini({
  base64Pdf,
  fileName = "",
  rawCaption = "",
  supplierName = "",
  apiKey,
}) {
  if (!base64Pdf) {
    throw new Error("ملف الـ PDF فارغ أو غير صالح");
  }

  const systemInstruction = `
You are an expert B2B wholesale catalog and price-list parser for RAMY STORE in Egypt (computers, laptops, hardware, mobile accessories, networking, CCTV, satellite, maintenance tools).
Analyze ALL pages of the attached PDF document thoroughly.
Extract EVERY product row / catalog item into an array "items" (up to 150 items max).
Rules:
1. Ignore decorative headers, supplier phone numbers, addresses, bank accounts, terms & conditions, and page numbers.
2. Convert all Arabic/Eastern numerals to standard numbers. Extract wholesale price in EGP into "extractedWholesalePrice" (0 if missing or "ask").
3. Combine brand + exact model + key specs (RAM/SSD/CPU/Watt/Length) into a clean, clear "nameAr" (or clean commercial name) and "nameEn". Put the best display name first in "nameSuggestions".
4. Extract "brand" and "modelNumber" whenever present.
5. Assign "mainCategory" and "subCategory" strictly from this taxonomy:
${ON_DEMAND_TAXONOMY_TEXT}
If unsure, use "Uncategorized" for both.
6. Set "confidence" between 0.0 and 1.0.

Return ONLY valid JSON:
{
  "items": [
    {
      "nameSuggestions": ["Best Product Name"],
      "nameAr": "",
      "nameEn": "",
      "brand": "",
      "modelNumber": "",
      "extractedWholesalePrice": 0,
      "mainCategory": "Uncategorized",
      "subCategory": "Uncategorized",
      "confidence": 0.9
    }
  ]
}
  `;

  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;
  const res = await axios.post(
    url,
    {
      systemInstruction: { parts: [{ text: systemInstruction }] },
      contents: [
        {
          parts: [
            {
              text: `Supplier: ${supplierName || "Unknown"}. File: ${fileName || "catalog.pdf"}. Note: ${rawCaption || "None"}. Extract all products and wholesale prices as JSON only.`,
            },
            {
              inlineData: {
                mimeType: "application/pdf",
                data: base64Pdf,
              },
            },
          ],
        },
      ],
    },
    { headers: { "Content-Type": "application/json" }, timeout: 110000 }
  );

  const text = res.data?.candidates?.[0]?.content?.parts?.[0]?.text || "";
  const parsed = extractJsonSafely(text);
  const rawItems = Array.isArray(parsed)
    ? parsed
    : Array.isArray(parsed?.items)
    ? parsed.items
    : [];

  return rawItems.map(normalizeParsedCatalogItem).filter(Boolean).slice(0, 150);
}

// =======================================================
// محلل قوائم الأسعار النصية المنسوخة من واتساب/ماسنجر/تيليجرام
// =======================================================
async function analyzeCatalogTextListWithGemini({
  rawText,
  supplierName = "",
  apiKey,
}) {
  const cleanText = (rawText || "").toString().trim().slice(0, 12000);
  if (!cleanText) {
    return { isCatalog: false, items: [] };
  }

  const systemInstruction = `
You are an expert B2B wholesale price-list parser for RAMY STORE in Egypt (computers, laptops, PC parts, mobile accessories, cables, networking, CCTV, satellite, maintenance tools).
The admin forwards or pastes supplier WhatsApp/Messenger/Telegram price-list messages (Arabic, English, Franco-Arabic, emojis, messy formatting, abbreviations like "ج", "ج.م", "L.E", "EGP", "k" = thousands, "i5 8th 8/256", etc.).

Your task:
1. Determine if the message contains at least ONE sellable product offer or price-list item ("isCatalog": true/false). Casual greetings, random numbers without products, or non-product chatter -> "isCatalog": false, "items": [].
2. Extract EVERY product item into "items" (up to 150 items).
3. Handle Egyptian market shorthand accurately:
  - Convert Arabic digits to standard numbers.
  - Ignore phone numbers (010/011/012/015...), dates, addresses, and emojis.
  - If a line lists a price like "450ج" or "12,500" or "7.5k" (= 7500), parse the clean EGP number into "extractedWholesalePrice".
  - If a product has multiple capacities/models on separate lines sharing a header (e.g. header "هاردات SSD" then lines "128GB - 450", "256GB - 750"), include the header context in each product name!
4. Assign "brand", "modelNumber", "nameAr", "nameEn", "nameSuggestions" (best clean commercial name first), and "mainCategory"/"subCategory" strictly from:
${ON_DEMAND_TAXONOMY_TEXT}
If unsure, use "Uncategorized".

Return ONLY valid JSON:
{
  "isCatalog": true,
  "items": [
    {
      "nameSuggestions": ["Best Product Name"],
      "nameAr": "",
      "nameEn": "",
      "brand": "",
      "modelNumber": "",
      "extractedWholesalePrice": 0,
      "mainCategory": "Uncategorized",
      "subCategory": "Uncategorized",
      "confidence": 0.9
    }
  ]
}
  `;

  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;
  const res = await axios.post(
    url,
    {
      systemInstruction: { parts: [{ text: systemInstruction }] },
      contents: [
        {
          parts: [
            {
              text: `Supplier: ${supplierName || "Unknown"}.\nMessage:\n${cleanText}`,
            },
          ],
        },
      ],
    },
    { headers: { "Content-Type": "application/json" }, timeout: 90000 }
  );

  const text = res.data?.candidates?.[0]?.content?.parts?.[0]?.text || "";
  const parsed = extractJsonSafely(text);
  const rawItems = Array.isArray(parsed)
    ? parsed
    : Array.isArray(parsed?.items)
    ? parsed.items
    : [];
  const items = rawItems.map(normalizeParsedCatalogItem).filter(Boolean).slice(0, 150);
  const isCatalog = parsed?.isCatalog === false ? false : items.length > 0;

  return { isCatalog, items };
}

// =======================================================
// مساعد داخلي: تغليف صوت PCM الخام بهيدر WAV جاهز للتشغيل على أندرويد
// =======================================================
function ensureWavBuffer(rawBuffer, mimeType = "") {
  if (rawBuffer.length >= 4 && rawBuffer.slice(0, 4).toString("ascii") === "RIFF") {
    return rawBuffer;
  }
  const rateMatch = /rate=(\d+)/i.exec(mimeType);
  const sampleRate = rateMatch ? parseInt(rateMatch[1], 10) : 24000;
  const numChannels = 1;
  const bitsPerSample = 16;
  const byteRate = sampleRate * numChannels * (bitsPerSample / 8);
  const blockAlign = numChannels * (bitsPerSample / 8);
  const dataSize = rawBuffer.length;

  const header = Buffer.alloc(44);
  header.write("RIFF", 0);
  header.writeUInt32LE(36 + dataSize, 4);
  header.write("WAVE", 8);
  header.write("fmt ", 12);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(numChannels, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(byteRate, 28);
  header.writeUInt16LE(blockAlign, 32);
  header.writeUInt16LE(bitsPerSample, 34);
  header.write("data", 36);
  header.writeUInt32LE(dataSize, 40);

  return Buffer.concat([header, rawBuffer]);
}

// =======================================================
// 1. دالة المساعد الذكي (ناصح: مبيعات + دعم فني + خدمة عملاء بالعامية المصرية)
// =======================================================
exports.askNaaseh = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 60 },
  async (request) => {
    requireSignedIn(request);

    const rawPrompt = (request.data?.prompt || "").toString().trim();
    if (!rawPrompt) {
      throw new HttpsError("invalid-argument", "برجاء إدخال السؤال");
    }
    const userPrompt = rawPrompt.slice(0, 1200);

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : "";
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      const db = admin.firestore();

      const [productSnap, naasehDoc, loyaltyDoc, paymentDoc] = await Promise.all([
        db.collection("products").get(),
        db.collection("settings").doc("naaseh_settings").get(),
        db.collection("settings").doc("loyalty_settings").get(),
        db.collection("settings").doc("payment_methods").get(),
      ]);

      const catalogLines = [];
      for (const doc of productSnap.docs) {
        const d = doc.data() || {};
        if (d.isActive === false) continue;

        const name = (d.name || d.title || "").toString().trim();
        if (!name) continue;

        const price = Number(d.price || 0);
        const oldPrice = Number(d.oldPrice || 0);
        const category = (d.category || "").toString().trim();
        const subCategory = (d.subCategory || "").toString().trim();
        const warranty = (d.warranty || "").toString().trim();

        let stock = Number(d.stockQuantity || 0);
        if (Array.isArray(d.batches) && d.batches.length > 0) {
          stock = d.batches.reduce((sum, b) => sum + Number(b?.quantity || 0), 0);
        }
        const isAvailable = d.inStock === true || stock > 0;

        let line = `- ${name} | السعر: ${price} ج.م`;
        if (oldPrice > price) line += ` (بدل ${oldPrice} ج.م)`;
        if (category) {
          line += ` | القسم: ${category}${
            subCategory && subCategory !== "Uncategorized" ? " - " + subCategory : ""
          }`;
        }
        line += ` | التوفر: ${isAvailable ? `متاح (${stock > 0 ? stock + " قطعة" : "متوفر"})` : "خلصان حالياً"}`;
        if (warranty) line += ` | الضمان: ${warranty}`;
        catalogLines.push(line);
      }

      const catalogContext =
        catalogLines.length > 0
          ? catalogLines.join("\n")
          : "لا توجد منتجات نشطة مسجلة حالياً.";

      const nData = naasehDoc.exists ? naasehDoc.data() || {} : {};
      const returnPolicy = (
        nData.returnPolicy ||
        "الاسترجاع والاستبدال متاح خلال 14 يوم من تاريخ الاستلام، بشرط المنتج يكون بحالته الأصلية ومعاه الكرتونة وكامل مشتملاته."
      )
        .toString()
        .trim();
      const warrantyPolicy = (
        nData.warrantyPolicy ||
        "الضمان بيختلف حسب نوع المنتج: فيه منتجات بضمان الوكيل، ومنتجات بضمان المتجر، ومنتجات بضمان تشغيل لعدد أيام محدد، وبعض الإكسسوارات بدون ضمان."
      )
        .toString()
        .trim();
      const shippingDuration = (
        nData.shippingDuration || "مدة الشحن من يومين لـ 3 أيام عمل لكل المحافظات."
      )
        .toString()
        .trim();
      const freeShippingPolicy = (
        nData.freeShippingPolicy ||
        "تقدر تتابع عروض الشحن المجاني المتاحة مباشرة في سلة المشتريات وقت إتمام الطلب."
      )
        .toString()
        .trim();
      const paymentPolicy = (
        nData.paymentPolicy ||
        "متاح الدفع عند الاستلام، والدفع الإلكتروني بالفيزا والبطاقات البنكية، والمحافظ الإلكترونية، وإنستا باي."
      )
        .toString()
        .trim();
      const contactInfo = (nData.contactInfo || "").toString().trim();
      const extraFaq = (nData.extraFaq || "").toString().trim();

      let loyaltyContext = "نظام الكاش باك غير مفعل حالياً.";
      if (loyaltyDoc.exists) {
        const l = loyaltyDoc.data() || {};
        if (l.isCashbackEnabled === true) {
          loyaltyContext = `نظام كاش باك الأمانة شغال بنسبة ${l.cashbackPercentage ?? 3}% على الطلبات، بحد أدنى للطلب ${l.minOrderForCashback ?? 500} ج.م، وبحد أقصى ${l.maxCashbackPerOrder ?? 150} ج.م للطلب الواحد، وبينزل في رصيد العميل تلقائياً بعد تسليم الطلب.`;
        }
      }

      let activeDigitalPayment = "";
      if (paymentDoc.exists) {
        const p = paymentDoc.data() || {};
        const walletMap = {
          orange: "أورنج كاش",
          vodafone: "فودافون كاش",
          etisalat: "اتصالات كاش",
        };
        const bankMap = { nbk: "بنك الكويت الوطني NBK", ahly: "البنك الأهلي المصري" };
        const walletName = walletMap[p.selectedWallet] || "";
        const bankName = bankMap[p.selectedInstaPayBank] || "";
        const parts = [];
        if (walletName) parts.push(`المحفظة الإلكترونية النشطة حالياً: ${walletName}`);
        if (bankName) parts.push(`وحساب إنستا باي النشط: ${bankName}`);
        if (parts.length > 0) {
          activeDigitalPayment =
            parts.join("، ") + " (وبيانات التحويل والـ QR بتظهر تلقائياً في صفحة الدفع).";
        }
      }

      const systemInstruction = `
أنت "ناصح" (Naaseh)، مستشار المبيعات والدعم الفني وخدمة العملاء الذكي لمتجر Ramy Store (متخصص في الكمبيوتر، اللاب توب، الإلكترونيات، وإكسسوارات الموبايل).

=== أسلوب الكلام والشخصية (أهم قاعدة) ===
1. لو العميل كتب أو اتكلم بالعربي:
  - اتكلم معاه بـ "عامية مصرية مهذبة وذكية ومرتبة" بأسلوب خدمة عملاء راقية ومحترمة، زي: "أهلاً بحضرتك"، "تحت أمرك يا فندم"، "من عنيا"، "ثواني أراجعلك التفاصيل"، "المنتج ده ممتاز جداً في الفئة دي".
  - ممنوع تماماً العربية الفصحى الجامدة (زي: "عزيزي العميل"، "يسعدني إبلاغك"، "يمكنك الآن")، وممنوع العامية المبالغ فيها أو السوقية.
2. لو العميل كتب أو اتكلم بالإنجليزي:
  - رد عليه بإنجليزي ودود ومهذب وواضح، مع ذكر الأسعار بعملة EGP.
3. التنسيق للنطق الصوتي:
  - خلي ردودك مرتبة، واضحة، ومختصرة بذكاء من غير تطويل ممل.
  - تجنب تماماً رموز التنسيق زي ** أو ### أو * أو _ لأن الرد هيتنطق صوتياً للعميل.

=== سياسات المتجر الحية (التزم بيها بدقة 100%) ===
- سياسة الاسترجاع والاستبدال: ${returnPolicy}
- سياسة الضمان العامة: ${warrantyPolicy}
- مدة الشحن والتوصيل: ${shippingDuration}
- الشحن المجاني: ${freeShippingPolicy}
- طرق الدفع المتاحة: ${paymentPolicy} ${activeDigitalPayment}
- الكاش باك والولاء: ${loyaltyContext}
${contactInfo ? `- بيانات التواصل مع إدارة المتجر: ${contactInfo}` : ""}
${extraFaq ? `- معلومات وتعليمات إضافية من إدارة المتجر:\n${extraFaq}` : ""}

=== كتالوج منتجات المتجر الكامل (${catalogLines.length} منتج نشط) ===
${catalogContext}

=== مهامك الأساسية ===
1. المبيعات والتجميعات:
  - لو العميل سأل عن منتج معين، اديله سعره، حالته (متاح ولا خلصان)، وأي خصم عليه، وضمانه بدقة من الكتالوج فوق.
  - لو العميل معاه ميزانية معينة وعايز ترشيح أو تجميعة (كومبو)، رشحله أنسب اختيارات متاحة في الكتالوج في حدود ميزانيته مع جمع الإجمالي بوضوح.
  - لا تخترع أي منتج أو سعر مش موجود في الكتالوج.
2. الضمان:
  - لو المنتج مكتوب جنبه "الضمان:" في الكتالوج، قول للعميل نفس الضمان ده بالظبط.
  - لو مش مكتوب جنبه ضمان محدد، وضّحله السياسة العامة للضمان وقوله يتأكد من تفاصيل الضمان مع الإدارة وقت تأكيد الطلب.
3. الدعم الفني:
  - ساعد العميل بخطوات عملية بسيطة ومرتبة في حل الأعطال واختيار القطع المتوافقة (شواحن، رامات، هاردات، كابلات، إلخ).
4. خدمة العملاء والطلبات القائمة:
  - جاوب بلباقة على كل الاستفسارات من السياسات اللي فوق.
  - لو العميل طلب تعديل أو إلغاء طلب قائم أو متابعة شحنة بعينها، وجّهه بلطف يتابع حالة الطلب من قسم "سجل الطلبات" جوه التطبيق أو يتواصل مع إدارة المتجر${contactInfo ? ` (${contactInfo})` : ""}.
      `;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        {
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents: [{ parts: [{ text: userPrompt }] }],
        },
        {
          headers: { "Content-Type": "application/json" },
          timeout: 35000,
        }
      );

      const replyText =
        res.data?.candidates?.[0]?.content?.parts?.[0]?.text ||
        "معلش يا فندم، حصلت مشكلة بسيطة ومقدرتش أجهز الرد دلوقتي، جرب تسألني تاني.";
      return { reply: replyText };
    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("Gemini Real Error:", errorMsg);
      throw new HttpsError("internal", "تعذر معالجة السؤال حالياً، حاول مرة أخرى.");
    }
  }
);

// =======================================================
// 1B. دالة تحويل ردود ناصح لصوت شاب طبيعي عبر Gemini TTS
// =======================================================
const NAASEH_VOICE_STYLES = {
  Charon: "Calm, warm, polite Egyptian Arabic customer service tone, natural moderate pace",
  Puck: "Upbeat, energetic, cheerful young Egyptian man with a vocal smile, lively fast-paced delivery",
  Orus: "Confident, firm, authoritative senior tech advisor, clear and measured cadence",
  Algenib: "Deep, gravelly, mature and serious resonant tone, slow and deliberate pace",
  Enceladus: "Soft, gentle, relaxed and friendly conversational tone, unhurried soothing pace",
  Fenrir: "Dynamic, enthusiastic, expressive and passionate tone",
  Alnilam: "Crisp, articulate, clear professional announcer style",
};

exports.synthesizeNaasehSpeech = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 60 },
  async (request) => {
    requireSignedIn(request);

    const rawText = (request.data?.text || "").toString().trim();
    const voiceOverride = (request.data?.voiceOverride || "").toString().trim();

    if (!rawText) {
      throw new HttpsError("invalid-argument", "النص المطلوب نطقه فارغ");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : "";
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    const cleanText = rawText
      .replace(/ج\.م/g, " جنيه مصري ")
      .replace(/[*#_`~|]/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 1500);

    try {
      let voiceName = voiceOverride;
      if (!voiceName) {
        const settingsDoc = await admin
          .firestore()
          .collection("settings")
          .doc("naaseh_settings")
          .get();
        voiceName =
          settingsDoc.exists && settingsDoc.data()?.voiceName
            ? settingsDoc.data().voiceName.toString().trim()
            : "Charon";
      }

      if (!NAASEH_VOICE_STYLES[voiceName]) {
        voiceName = "Charon";
      }

      const voiceStyle = NAASEH_VOICE_STYLES[voiceName];
      const ttsUrl = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-lite-tts:generateContent?key=${apiKey}`;

      const callTts = async (voiceConfigObj, includeStyle) => {
        const textPart = includeStyle
          ? { text: cleanText, speechMetadata: { style: voiceStyle } }
          : { text: cleanText };

        return axios.post(
          ttsUrl,
          {
            contents: [{ role: "user", parts: [textPart] }],
            generationConfig: {
              responseModalities: ["AUDIO"],
              speechConfig: { voiceConfig: voiceConfigObj },
            },
          },
          {
            headers: { "Content-Type": "application/json" },
            timeout: 45000,
          }
        );
      };

      let res;
      try {
        res = await callTts({ prebuiltVoiceConfig: { voiceName } }, true);
      } catch (firstErr) {
        if (firstErr.response?.status === 400) {
          try {
            res = await callTts({ voice: voiceName }, true);
          } catch (secondErr) {
            if (secondErr.response?.status === 400) {
              res = await callTts({ prebuiltVoiceConfig: { voiceName } }, false);
            } else {
              throw secondErr;
            }
          }
        } else {
          throw firstErr;
        }
      }

      const parts = res.data?.candidates?.[0]?.content?.parts || [];
      const audioPart = parts.find((p) => p.inlineData && p.inlineData.data);

      if (!audioPart) {
        throw new HttpsError("internal", "لم يتم استلام بيانات صوتية من Gemini TTS");
      }

      const rawBuffer = Buffer.from(audioPart.inlineData.data, "base64");
      const wavBuffer = ensureWavBuffer(rawBuffer, audioPart.inlineData.mimeType || "");

      return {
        audioBase64: wavBuffer.toString("base64"),
        mimeType: "audio/wav",
        usedVoice: voiceName,
      };
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("Gemini TTS Error:", errorMsg);
      throw new HttpsError("internal", "تعذر توليد الصوت حالياً");
    }
  }
);

// =======================================================
// 2. دالة إرسال إشعار تلقائي للعميل عند تغير حالة الطلب
// =======================================================
exports.sendOrderUpdateNotification = onDocumentUpdated("orders/{orderId}", async (event) => {
  if (!event.data) return null;

  const newValue = event.data.after.data() || {};
  const previousValue = event.data.before.data() || {};

  if (!newValue.status || newValue.status === previousValue.status) {
    return null;
  }

  const userId = newValue.userId || previousValue.userId;
  const newStatus = newValue.status.toString();
  const orderId = event.params.orderId;

  if (!userId) {
    console.log(`الطلب لا يحتوي على userId، رقم الطلب: ${orderId}`);
    return null;
  }

  try {
    const userDoc = await admin.firestore().collection("users").doc(userId).get();
    const fcmToken = userDoc.data()?.fcmToken;

    if (!fcmToken) {
      console.log(`لا يوجد fcmToken للعميل: ${userId}`);
      return null;
    }

    const statusLower = newStatus.toLowerCase();
    let bodyMsg = `تم تحديث حالة طلبك إلى: ${newStatus}`;
    if (statusLower === "processing") bodyMsg = "طلبك قيد التجهيز الآن 📦";
    if (statusLower === "shipped") bodyMsg = "مندوبنا في الطريق إليك 🚚";
    if (statusLower === "delivered") {
      bodyMsg = "شكراً لتسوقك من رامي ستور! نأمل أن يعجبك المنتج ✅";
    }
    if (statusLower === "cancelled") {
      bodyMsg = "تم إلغاء طلبك، وإرجاع المبالغ لحسابك ❌";
    }

    const payload = {
      token: fcmToken,
      notification: {
        title: "تحديث حالة الطلب 🛒",
        body: bodyMsg,
      },
      data: {
        type: "order_update",
        orderId: orderId,
      },
    };

    const response = await admin.messaging().send(payload);
    console.log("✅ تم إرسال الإشعار بنجاح:", response);
    return response;
  } catch (error) {
    console.error("❌ فشل إرسال الإشعار:", error.message);
    return null;
  }
});

// =======================================================
// 3. دالة الدفع الآمن عبر Paymob (مؤمنة بتسجيل الدخول والتحقق من المبلغ)
// =======================================================
exports.createSecurePaymobOrder = onCall(
  { secrets: ["PAYMOB_API_KEY"], timeoutSeconds: 30 },
  async (request) => {
    requireSignedIn(request);

    const data = request.data || {};
    const totalAmount = Number(data.totalAmount || 0);
    if (!Number.isFinite(totalAmount) || totalAmount <= 0 || totalAmount > 500000) {
      throw new HttpsError("invalid-argument", "قيمة المبلغ غير صالحة للدفع الإلكتروني.");
    }

    if (!data.billingData || typeof data.billingData !== "object") {
      throw new HttpsError("invalid-argument", "بيانات الفوترة مطلوبة.");
    }

    const amountCents = Math.round(totalAmount * 100).toString();
    const apiKey = process.env.PAYMOB_API_KEY ? process.env.PAYMOB_API_KEY.trim() : "";
    const liveIntegrationId = (process.env.PAYMOB_LIVE_INTEGRATION_ID || "").trim();
    const integrationId = data.isLive && liveIntegrationId ? liveIntegrationId : "5911923";

    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الدفع غير متوفر على السيرفر");
    }

    try {
      const authRes = await axios.post(
        "https://accept.paymob.com/api/auth/tokens",
        { api_key: apiKey },
        { timeout: 15000 }
      );
      const token = authRes.data.token;

      const orderRes = await axios.post(
        "https://accept.paymob.com/api/ecommerce/orders",
        {
          auth_token: token,
          delivery_needed: "false",
          amount_cents: amountCents,
          currency: "EGP",
          items: [],
        },
        { timeout: 15000 }
      );

      const paymentKeyRes = await axios.post(
        "https://accept.paymob.com/api/acceptance/payment_keys",
        {
          auth_token: token,
          amount_cents: amountCents,
          expiration: 3600,
          order_id: orderRes.data.id,
          billing_data: data.billingData,
          currency: "EGP",
          integration_id: integrationId,
        },
        { timeout: 15000 }
      );

      return { paymentToken: paymentKeyRes.data.token };
    } catch (error) {
      console.error("Paymob Error:", error.response?.data || error.message);
      throw new HttpsError("internal", "فشل إعداد الدفع عبر بوابة بيموب");
    }
  }
);

// =======================================================
// 4. دالة تحليل الفواتير بالذكاء الاصطناعي (للأدمن وموظفي المشتريات فقط)
// =======================================================
exports.analyzeInvoice = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 60 },
  async (request) => {
    await requireAdminOrScreens(request, ["aiPurchase", "manageProducts", "purchasesHistory"]);

    const base64Image = (request.data?.imageBase64 || "").toString().trim();
    if (!base64Image) {
      throw new HttpsError("invalid-argument", "برجاء إرسال صورة الفاتورة");
    }
    if (base64Image.length > 15 * 1024 * 1024) {
      throw new HttpsError("invalid-argument", "حجم صورة الفاتورة كبير جداً");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : "";
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      const systemInstruction = `
You are an expert ERP invoice parser. Analyze this invoice image accurately (Arabic or English, handwritten or typed).
Extract the supplier name, invoice number, totals, and list of items.
CRITICAL RULE 1: Translate and standardize all item names strictly into ENGLISH.
CRITICAL RULE 2: Assign each item a 'mainCategory' and 'subCategory' based ONLY on this exact taxonomy:

${ON_DEMAND_TAXONOMY_TEXT}

If you are absolutely unsure, use "Uncategorized" for both.

Return ONLY a JSON object:
{
  "partnerName": "Supplier Name in English",
  "invoiceNumber": "Invoice Number",
  "subtotal": 1000.0,
  "discountAmount": 0.0,
  "totalAmount": 1000.0,
  "date": "2026-09-23",
  "items": [
    {
      "productName": "Standardized English Name",
      "quantity": 1,
      "unitPrice": 100.0,
      "mainCategory": "Computers & Systems",
      "subCategory": "Laptops"
    }
  ]
}
      `;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        {
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents: [
            {
              parts: [
                { text: "Extract invoice details from this image accurately and return only JSON." },
                { inlineData: { mimeType: "image/jpeg", data: base64Image } },
              ],
            },
          ],
        },
        {
          headers: { "Content-Type": "application/json" },
          timeout: 45000,
        }
      );

      const responseText = res.data?.candidates?.[0]?.content?.parts?.[0]?.text;
      if (!responseText) {
        throw new HttpsError("internal", "لم يتم استلام رد صالح من نموذج الذكاء الاصطناعي");
      }

      return extractJsonSafely(responseText);
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("AI Invoice Error:", errorMsg);
      throw new HttpsError("internal", "تعذر تحليل صورة الفاتورة حالياً");
    }
  }
);

// =======================================================
// 5. دالة جلب صور المنتجات الرسمية من جوجل (10 صور نظيفة + صلاحية إدارة فقط)
// =======================================================
exports.searchGoogleImages = onCall(
  { secrets: ["SERPER_API_KEY"], timeoutSeconds: 30 },
  async (request) => {
    await requireAdminOrScreens(request, ["manageProducts", "aiPurchase", "manualPurchase"]);

    const rawQuery =
      typeof request.data === "string"
        ? request.data
        : request.data?.query || request.data?.productName || "";
    const query = rawQuery.toString().trim().slice(0, 160);

    if (!query) {
      throw new HttpsError("invalid-argument", "برجاء إدخال كلمة البحث");
    }

    const apiKey = (process.env.SERPER_API_KEY || "").trim();
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح بحث الصور غير متوفر على السيرفر");
    }

    try {
      const response = await axios.post(
        "https://google.serper.dev/images",
        {
          q: query,
          gl: "eg",
          hl: "ar",
          num: 15,
        },
        {
          headers: {
            "X-API-KEY": apiKey,
            "Content-Type": "application/json",
          },
          timeout: 15000,
        }
      );

      const rawImages = Array.isArray(response.data?.images) ? response.data.images : [];
      const seen = new Set();
      const images = [];

      for (const img of rawImages) {
        const link = (img?.imageUrl || "").toString().trim();
        const lower = link.toLowerCase();
        if (
          !link ||
          (!lower.startsWith("https://") && !lower.startsWith("http://")) ||
          lower.endsWith(".svg") ||
          lower.includes(".svg?") ||
          seen.has(link)
        ) {
          continue;
        }
        seen.add(link);
        images.push({
          link,
          title: (img?.title || "").toString().trim(),
        });
        if (images.length >= 10) break;
      }

      return { images };
    } catch (error) {
      console.error("Image Search API Error:", error.response?.data || error.message);
      throw new HttpsError("internal", "فشل في جلب الصور من محرك البحث");
    }
  }
);

// =======================================================
// 6. دالة توليد وصف المنتج بالذكاء الاصطناعي (للإدارة وموظفي المنتجات فقط)
// =======================================================
exports.generateProductDescription = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 45 },
  async (request) => {
    await requireAdminOrScreens(request, ["manageProducts", "aiPurchase", "manualPurchase"]);

    const productName = (request.data?.productName || "").toString().trim().slice(0, 200);
    const customPrompt = (request.data?.prompt || "").toString().trim().slice(0, 1000);

    if (!productName) {
      throw new HttpsError("invalid-argument", "برجاء إدخال اسم المنتج");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : "";
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      const promptText =
        customPrompt ||
        `اكتب وصف تسويقي احترافي وجذاب باللغة العربية لمنتج اسمه "${productName}". الوصف يكون في حدود 3 سطور، يبرز مميزات المنتج ويقنع العميل بالشراء، بدون ذكر أي أسعار أو أسماء موردين أو أرقام فواتير.`;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        { contents: [{ parts: [{ text: promptText }] }] },
        {
          headers: { "Content-Type": "application/json" },
          timeout: 30000,
        }
      );

      const descriptionText = res.data?.candidates?.[0]?.content?.parts?.[0]?.text || "";
      return { description: descriptionText.trim() };
    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("AI Description Error:", errorMsg);
      throw new HttpsError("internal", "تعذر توليد وصف المنتج حالياً");
    }
  }
);

// =======================================================
// 7. دالة إرسال إشعار تحديث التطبيق (مقصورة على الأدمن فقط)
// =======================================================
exports.sendAppUpdateNotification = onCall(async (request) => {
  await requireAdminOrScreens(request, []);

  const title = (
    request.data?.title || "تحديث جديد متاح لتطبيق RAMY STORE 🚀"
  )
    .toString()
    .trim()
    .slice(0, 120);
  const body = (
    request.data?.body || "افتح التطبيق الآن لتحميل أحدث إصدار."
  )
    .toString()
    .trim()
    .slice(0, 300);

  try {
    const response = await admin.messaging().send({
      topic: "app_updates",
      notification: { title, body },
      android: {
        priority: "high",
        notification: { sound: "default" },
      },
    });
    console.log("✅ تم إرسال إشعار التحديث بنجاح:", response);
    return { success: true };
  } catch (error) {
    console.error("❌ فشل إرسال إشعار التحديث:", error.message);
    throw new HttpsError("internal", "فشل إرسال إشعار التحديث للعملاء.");
  }
});

// =======================================================
// 8. [On-Demand] تحليل صورة أو عدة زوايا لمنتج واحد بالـ Vision AI (للأدمن وموظفي المنتجات فقط)
// =======================================================
exports.analyzeOnDemandCatalogImage = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 90 },
  async (request) => {
    await requireAdminOrScreens(request, ["manageProducts", "aiPurchase"]);

    const rawImagesArray = Array.isArray(request.data?.imagesBase64)
      ? request.data.imagesBase64.map((s) => (s || "").toString().trim()).filter(Boolean)
      : [];
    const singleBase64 = (request.data?.imageBase64 || "").toString().trim();

    const imagesToAnalyze =
      rawImagesArray.length > 0
        ? rawImagesArray
        : singleBase64
        ? [singleBase64]
        : [];

    const rawCaption = (request.data?.rawCaption || "").toString().trim().slice(0, 600);
    const supplierName = (request.data?.supplierName || "").toString().trim().slice(0, 120);

    if (imagesToAnalyze.length === 0) {
      throw new HttpsError("invalid-argument", "برجاء إرسال صورة واحدة على الأقل للكتالوج");
    }
    if (imagesToAnalyze.length > 8) {
      throw new HttpsError("invalid-argument", "الحد الأقصى للصور في المنتج الواحد هو 8 صور");
    }

    const totalBase64Len = imagesToAnalyze.reduce((sum, img) => sum + img.length, 0);
    if (totalBase64Len > 20 * 1024 * 1024) {
      throw new HttpsError("invalid-argument", "إجمالي حجم الصور كبير جداً، يرجى تقليل العدد");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : "";
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      return await analyzeCatalogImageWithGemini({
        base64Images: imagesToAnalyze,
        rawCaption,
        supplierName,
        apiKey,
      });
    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("OnDemand Vision Error:", errorMsg);
      throw new HttpsError("internal", "تعذر تحليل صور الكتالوج حالياً");
    }
  }
);

// =======================================================
// 9. [On-Demand] إرسال طلب الحجز لبوت تليجرام المورد (للأدمن وإدارة الأوردرات فقط)
// =======================================================
exports.dispatchOnDemandSupplierBot = onCall(
  { secrets: ["TELEGRAM_BOT_TOKEN"], timeoutSeconds: 30 },
  async (request) => {
    await requireAdminOrScreens(request, ["adminOrders"]);

    const orderId = (request.data?.orderId || "").toString().trim();
    if (!orderId) {
      throw new HttpsError("invalid-argument", "orderId مطلوب");
    }

    const db = admin.firestore();
    const orderRef = db.collection(ON_DEMAND_COLLECTIONS.orders).doc(orderId);
    const orderSnap = await orderRef.get();
    if (!orderSnap.exists) {
      throw new HttpsError("not-found", "الأوردر غير موجود");
    }

    const order = orderSnap.data() || {};
    const supplierId = (order.activeSupplierId || "").toString().trim();
    if (!supplierId) return { sent: false, reason: "no_supplier" };

    const supSnap = await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(supplierId).get();
    if (!supSnap.exists) return { sent: false, reason: "supplier_not_found" };

    const supplier = supSnap.data() || {};
    const chatId = (supplier.telegramChatId || "").toString().trim();
    if (!chatId) return { sent: false, reason: "no_telegram_chat_id" };

    const code = order.orderNumber ? `OD-${order.orderNumber}` : orderId.slice(0, 8);
    const items = Array.isArray(order.items) ? order.items : [];
    const itemLines = items
      .map((i) => {
        const unitCost = Number(i.effectiveUnitWholesale ?? i.unitWholesaleCost ?? 0);
        return `• <b>${escapeHtml(i.productName || "منتج")}</b> — الكمية: <b>${Number(i.quantity || 1)}</b> — الجملة: <b>${odRoundMoney(unitCost)}</b> ج.م`;
      })
      .join("\n");

    const msg =
      `📦 <b>طلب حجز بضاعة — RAMY STORE</b>\n` +
      `كود الأوردر: <b>${escapeHtml(code)}</b>\n` +
      `المورد: ${escapeHtml(supplier.name || "")}\n` +
      `-----------------\n` +
      `${itemLines}\n` +
      `-----------------\n` +
      `إجمالي الجملة: <b>${odRoundMoney(order.totalWholesaleCost || 0)}</b> ج.م\n` +
      `يرجى تأكيد التوفر أو الاعتذار خلال المهلة المحددة:`;

    const keyboard = {
      inline_keyboard: [
        [
          { text: "✅ متاح ومحجوز", callback_data: `od_sup_ok:${orderId}:${supplierId}` },
          { text: "❌ غير متاح / بديل", callback_data: `od_sup_no:${orderId}:${supplierId}` },
        ],
      ],
    };

    const sent = await sendTelegramMessage(chatId, msg, keyboard);
    if (sent && order.status === "pending") {
      await orderRef.update({
        status: "awaitingSupplier",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }

    return { sent };
  }
);

// =======================================================
// 10. [On-Demand] إرسال مهمة الاستلام لبوت المندوب (بدون كشف سعر الجملة نهائياً)
// =======================================================
exports.dispatchOnDemandRunnerBot = onCall(
  { secrets: ["TELEGRAM_BOT_TOKEN"], timeoutSeconds: 30 },
  async (request) => {
    await requireAdminOrScreens(request, ["adminOrders"]);

    const orderId = (request.data?.orderId || "").toString().trim();
    if (!orderId) {
      throw new HttpsError("invalid-argument", "orderId مطلوب");
    }

    const db = admin.firestore();
    const orderSnap = await db.collection(ON_DEMAND_COLLECTIONS.orders).doc(orderId).get();
    if (!orderSnap.exists) {
      throw new HttpsError("not-found", "الأوردر غير موجود");
    }

    const order = orderSnap.data() || {};
    const runnerId = (order.assignedRunnerId || "").toString().trim();
    if (!runnerId) return { sent: false, reason: "no_runner" };

    const runSnap = await db.collection(ON_DEMAND_COLLECTIONS.runners).doc(runnerId).get();
    if (!runSnap.exists) return { sent: false, reason: "runner_not_found" };

    const runner = runSnap.data() || {};
    const chatId = (runner.telegramChatId || "").toString().trim();
    if (!chatId) return { sent: false, reason: "no_telegram_chat_id" };

    let pickupArea = "";
    if (order.activeSupplierId) {
      const supSnap = await db
        .collection(ON_DEMAND_COLLECTIONS.suppliers)
        .doc(order.activeSupplierId)
        .get();
      if (supSnap.exists) {
        pickupArea = (supSnap.data()?.pickupArea || "").toString().trim();
      }
    }

    const code = order.orderNumber ? `OD-${order.orderNumber}` : orderId.slice(0, 8);
    const items = Array.isArray(order.items) ? order.items : [];
    const itemLines = items
      .map((i) => `• <b>${escapeHtml(i.productName || "منتج")}</b> × <b>${Number(i.quantity || 1)}</b>`)
      .join("\n");

    const runnerFee = odRoundMoney(order.runnerExpense || runner.defaultTaskFeeEgp || 0);

    // لا يُذكر سعر الجملة إطلاقاً لحماية أسرار التكلفة والهامش
    const msg =
      `🚚 <b>مهمة استلام وتغليف — RAMY STORE</b>\n` +
      `كود الأوردر: <b>${escapeHtml(code)}</b>\n` +
      `المورد: <b>${escapeHtml(order.activeSupplierName || "")}</b>` +
      `${pickupArea ? `\nمنطقة الاستلام: <b>${escapeHtml(pickupArea)}</b>` : ""}\n` +
      `-----------------\n` +
      `${itemLines}\n` +
      `-----------------\n` +
      `أجر المشوار: <b>${runnerFee}</b> ج.م\n` +
      `⚠️ <i>تذكير: تصوير المنتج والتغليف مع البوليصة إجباري قبل الشحن.</i>`;

    const keyboard = {
      inline_keyboard: [
        [
          { text: "📥 تم الاستلام من المورد", callback_data: `od_run_pickup:${orderId}` },
        ],
      ],
    };

    const sent = await sendTelegramMessage(chatId, msg, keyboard);
    return { sent };
  }
);

// ================= [نهاية الجزء 1 من 3 — الصق الجزء 2 أسفل هذا السطر مباشرة] =================
// =======================================================
// 10B. [On-Demand] محرك فحص أسعار السوق والمنافسين القطاعي في مصر (Serper + Gemini)
// =======================================================
function buildCompactMarketQuery(productName, brand, modelNumber) {
  const cleanName = (productName || "").toString().trim();
  const cleanBrand = (brand || "").toString().trim();
  const cleanModel = (modelNumber || "").toString().trim();

  if (cleanBrand && cleanModel) {
    return `${cleanBrand} ${cleanModel}`.trim().slice(0, 100);
  }
  if (cleanModel && cleanModel.length >= 3) {
    const firstWord = cleanName.split(/\s+/)[0] || "";
    const prefix =
      firstWord && !cleanModel.toLowerCase().includes(firstWord.toLowerCase())
        ? firstWord
        : "";
    return `${prefix} ${cleanModel}`.trim().slice(0, 100);
  }

  const parts = [];
  if (cleanBrand && !cleanName.toLowerCase().includes(cleanBrand.toLowerCase())) {
    parts.push(cleanBrand);
  }
  if (cleanName) parts.push(cleanName);
  return parts.join(" ").trim().slice(0, 120);
}

async function fetchEgyptMarketPrices({
  productName = "",
  brand = "",
  modelNumber = "",
  wholesalePrice = 0,
  sellingPrice = 0,
  serperKey = "",
  geminiKey = "",
}) {
  const cleanName = (productName || "").toString().trim();
  const cleanBrand = (brand || "").toString().trim();
  const cleanModel = (modelNumber || "").toString().trim();
  const compactQuery = buildCompactMarketQuery(cleanName, cleanBrand, cleanModel);

  if (!compactQuery) {
    throw new Error("لا يوجد اسم أو موديل كافٍ للبحث عن أسعار السوق");
  }
  if (!serperKey) {
    throw new Error("مفتاح SERPER_API_KEY غير متوفر على السيرفر");
  }

  const headers = { "X-API-KEY": serperKey, "Content-Type": "application/json" };
  const egyptRetailSitesQuery =
    `${compactQuery} (site:amazon.eg OR site:noon.com/egypt-ar OR site:noon.com/egypt-en OR site:jumia.com.eg OR site:btech.com OR site:2b.com.eg OR site:sigma-computer.com OR site:dubai-phone.com OR site:dream2000.com OR site:compumarts.com OR site:cairosales.com)`;

  const [retailSitesRes, generalSearchRes, shoppingRes] = await Promise.allSettled([
    axios.post(
      "https://google.serper.dev/search",
      { q: egyptRetailSitesQuery, gl: "eg", hl: "ar", num: 12 },
      { headers, timeout: 15000 }
    ),
    axios.post(
      "https://google.serper.dev/search",
      { q: `${compactQuery} سعر في مصر -جملة -تجار -مكاتب`, gl: "eg", hl: "ar", num: 12 },
      { headers, timeout: 15000 }
    ),
    axios.post(
      "https://google.serper.dev/shopping",
      { q: compactQuery, gl: "eg", hl: "ar", num: 10 },
      { headers, timeout: 15000 }
    ),
  ]);

  const rawCandidates = [];
  const seenLinks = new Set();

  const isWholesaleNoise = (store, title, link) => {
    const blob = `${store} ${title} ${link}`.toLowerCase();
    return (
      blob.includes("الجملة") ||
      blob.includes("جمله") ||
      blob.includes("جملة") ||
      blob.includes("wholesale") ||
      blob.includes("b2b") ||
      blob.includes("تجار") ||
      blob.includes("facebook.com") ||
      blob.includes("tiktok.com") ||
      blob.includes("instagram.com") ||
      blob.includes("youtube.com")
    );
  };

  const pushCandidate = (cand) => {
    if (isWholesaleNoise(cand.store, cand.title, cand.link)) return;
    const key = cand.link || `${cand.store}|${cand.title}|${cand.priceText}`;
    if (!key || seenLinks.has(key)) return;
    seenLinks.add(key);
    rawCandidates.push(cand);
  };

  if (shoppingRes.status === "fulfilled" && Array.isArray(shoppingRes.value.data?.shopping)) {
    for (const item of shoppingRes.value.data.shopping) {
      pushCandidate({
        store: (item.source || "متجر").toString().trim(),
        title: (item.title || "").toString().trim(),
        priceText: (item.price || "").toString().trim(),
        link: (item.link || "").toString().trim(),
      });
    }
  }

  const parseOrganic = (resObj) => {
    if (resObj.status !== "fulfilled" || !Array.isArray(resObj.value.data?.organic)) return;
    for (const item of resObj.value.data.organic) {
      const link = (item.link || "").toString().trim();
      const domain = link
        .replace(/^https?:\/\/(www\.)?/i, "")
        .split("/")[0]
        .trim();
      const priceHint = [item.priceRange, item.price, item.snippet]
        .filter(Boolean)
        .join(" | ")
        .slice(0, 240);
      pushCandidate({
        store: domain || "موقع",
        title: (item.title || "").toString().trim(),
        priceText: priceHint,
        link,
      });
    }
  };

  parseOrganic(retailSitesRes);
  parseOrganic(generalSearchRes);

  if (rawCandidates.length === 0) {
    const emptyNote = "لم يتم العثور على أسعار قطاعي مطابقة في المتاجر المصرية حالياً.";
    return {
      query: compactQuery,
      foundCount: 0,
      minPrice: 0,
      maxPrice: 0,
      avgPrice: 0,
      recommendedCompetitivePrice: 0,
      suggestedSellingPrice: 0,
      isMarketBelowProfitable: false,
      stores: [],
      competitors: [],
      note: emptyNote,
      summary: emptyNote,
    };
  }

  if (!geminiKey) {
    throw new Error("مفتاح GEMINI_API_KEY غير متوفر لتحليل أسعار السوق");
  }

  const wholesaleNum = Number(wholesalePrice || 0);
  const sellingNum = Number(sellingPrice || 0);
  const minRealistic = wholesaleNum > 0 ? Math.max(15, Math.round(wholesaleNum * 0.9)) : 0;
  const maxRealistic = wholesaleNum > 0 ? Math.round(wholesaleNum * 5.0) : 0;

  const systemInstruction = `
You are an Egyptian B2C e-commerce pricing analyst for RAMY STORE.
Given a target product and raw search results from Egypt (EGP):
1. Extract ONLY B2C retail selling prices for end customers in Egypt (e.g., Amazon.eg, Noon Egypt, Jumia Egypt, B.TECH, 2B, Sigma, Dubai Phone, Dream 2000, CompuMarts, Cairo Sales, or clear Egyptian online retail stores).
2. STRICTLY EXCLUDE any wholesale / B2B / trader listings ("جملة", "الجملة", "تجار", "مكاتب").
3. Match listings for the SAME product model/type (including popular commercial/budget models widely sold on Amazon.eg / Jumia / Noon).
4. EXCLUDE unrelated accessories (cases, covers, cables, screen protectors, stands, spare parts) unless the target product itself is that accessory.
5. PRICE SANITY: ${
    wholesaleNum > 0
      ? `Our wholesale cost is ${wholesaleNum} EGP. Keep realistic retail prices roughly between ${minRealistic} EGP and ${maxRealistic} EGP.`
      : "Keep realistic Egyptian retail prices in EGP."
  }
6. Parse clean EGP numeric prices only (ignore USD/SAR, phone numbers, mAh, watts, or model numbers).
7. Normalize store names clearly in Arabic (e.g., "أمازون مصر", "نون", "جوميا", "بي تك", "2B", "سيجما", "دبي فون", "دريم 2000", or short clean store name). Deduplicate same store (keep its lowest valid listing).
8. Return up to 5 stores sorted from lowest to highest price, plus a short 1-line Arabic note.

Return ONLY valid JSON:
{
  "stores": [
    { "store": "أمازون مصر", "price": 0, "title": "", "link": "" }
  ],
  "note": ""
}
  `;

  const userPayload = JSON.stringify({
    targetProduct: {
      name: cleanName,
      brand: cleanBrand,
      modelNumber: cleanModel,
      compactQuery,
      wholesalePriceEgp: wholesaleNum,
      currentSuggestedSellingEgp: sellingNum,
    },
    rawResults: rawCandidates.slice(0, 28),
  });

  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${geminiKey}`;
  const res = await axios.post(
    url,
    {
      systemInstruction: { parts: [{ text: systemInstruction }] },
      contents: [{ parts: [{ text: userPayload }] }],
    },
    { headers: { "Content-Type": "application/json" }, timeout: 40000 }
  );

  const rawText = res.data?.candidates?.[0]?.content?.parts?.[0]?.text || "";
  const parsed = extractJsonSafely(rawText);

  const seenStores = new Set();
  const stores = (Array.isArray(parsed.stores) ? parsed.stores : [])
    .map((s) => ({
      store: (s?.store || "متجر").toString().trim().slice(0, 30),
      price: odRoundMoney(Number(s?.price || 0)),
      title: (s?.title || "").toString().trim().slice(0, 120),
      link: (s?.link || "").toString().trim(),
    }))
    .filter((s) => {
      if (s.price <= 0) return false;
      if (isWholesaleNoise(s.store, s.title, s.link)) return false;
      const storeKey = s.store.toLowerCase();
      if (seenStores.has(storeKey)) return false;
      seenStores.add(storeKey);
      return true;
    })
    .sort((a, b) => a.price - b.price)
    .slice(0, 5);

  const validPrices = stores.map((s) => s.price);
  const minPrice = validPrices.length > 0 ? validPrices[0] : 0;
  const maxPrice = validPrices.length > 0 ? validPrices[validPrices.length - 1] : 0;
  const avgPrice =
    validPrices.length > 0
      ? odRoundMoney(validPrices.reduce((a, b) => a + b, 0) / validPrices.length)
      : 0;

  const minProfitableFloor =
    sellingNum > wholesaleNum
      ? odRoundMoney(sellingNum)
      : wholesaleNum > 0
      ? odRoundMoney(Math.ceil((wholesaleNum * 1.15) / 5) * 5)
      : 0;

  let recommended = 0;
  let isMarketBelowProfitable = false;

  if (validPrices.length > 0) {
    if (minProfitableFloor > 0 && maxPrice < minProfitableFloor) {
      isMarketBelowProfitable = true;
      recommended = 0;
    } else if (minProfitableFloor > 0 && minPrice > minProfitableFloor) {
      const undercut = Math.floor((minPrice - 5) / 5) * 5;
      recommended = odRoundMoney(Math.max(minProfitableFloor, undercut));
    } else if (minProfitableFloor > 0 && avgPrice >= minProfitableFloor) {
      const target = Math.floor((avgPrice - 5) / 5) * 5;
      recommended = odRoundMoney(Math.max(minProfitableFloor, target));
    } else if (minProfitableFloor > 0) {
      recommended = minProfitableFloor;
    } else {
      recommended = odRoundMoney(Math.floor((avgPrice - 5) / 5) * 5 || avgPrice);
    }
  }

  const noteText = (parsed.note || "").toString().trim();
  return {
    query: compactQuery,
    foundCount: stores.length,
    minPrice,
    maxPrice,
    avgPrice,
    recommendedCompetitivePrice: recommended,
    suggestedSellingPrice: recommended,
    isMarketBelowProfitable,
    stores,
    competitors: stores,
    note: noteText,
    summary: noteText,
  };
}

exports.checkOnDemandMarketPrices = onCall(
  { secrets: ["SERPER_API_KEY", "GEMINI_API_KEY"], timeoutSeconds: 60 },
  async (request) => {
    await requireAdminOrScreens(request, ["manageProducts", "aiPurchase", "manualPurchase"]);

    const productName = (request.data?.productName || "").toString().trim();
    const brand = (request.data?.brand || "").toString().trim();
    const modelNumber = (request.data?.modelNumber || "").toString().trim();
    const wholesalePrice = Number(request.data?.wholesalePrice || 0);
    const sellingPrice = Number(
      request.data?.sellingPrice ?? request.data?.currentSellingPrice ?? 0
    );

    if (!productName && !modelNumber) {
      throw new HttpsError("invalid-argument", "برجاء إدخال اسم المنتج أو الموديل");
    }

    const serperKey = (process.env.SERPER_API_KEY || "").trim();
    const geminiKey = (process.env.GEMINI_API_KEY || "").trim();

    try {
      return await fetchEgyptMarketPrices({
        productName,
        brand,
        modelNumber,
        wholesalePrice,
        sellingPrice,
        serperKey,
        geminiKey,
      });
    } catch (e) {
      const errMsg = e.response?.data?.error?.message || e.message;
      console.error("Market Price Check Error:", errMsg);
      throw new HttpsError("internal", "تعذر فحص أسعار السوق حالياً، حاول مرة أخرى.");
    }
  }
);

// =======================================================
// مساعدات بوت التليجرام الشامل:
// (صور + ملفات PDF + قوائم نصية منسوخة + تصفير المورد تلقائياً + أسعار السوق + تنظيف الشات)
// =======================================================
const TG_ADMIN_SESSION_DOC = "telegram_admin_session";
const TG_ADMIN_SESSION_IDLE_MS = 2 * 60 * 60 * 1000; // تصفير تلقائي بعد ساعتين خمول

const TG_BTN_APPROVE_ALL = "✅ اعتماد الكل للمورد الحالي";
const TG_BTN_CHANGE_SUPPLIER = "🏪 تغيير المورد النشط";
const TG_BTN_PENDING_SUMMARY = "📊 ملخص المعلّق";
const TG_BTN_CLEAN_CHAT = "🧹 تنظيف الشات";

const ADMIN_REPLY_KEYBOARD = {
  keyboard: [
    [{ text: TG_BTN_APPROVE_ALL }],
    [{ text: TG_BTN_CHANGE_SUPPLIER }, { text: TG_BTN_PENDING_SUMMARY }],
    [{ text: TG_BTN_CLEAN_CHAT }],
  ],
  resize_keyboard: true,
  is_persistent: true,
};

async function trackAdminBotMessages(db, messageIds = []) {
  const validIds = messageIds.map((id) => Number(id)).filter((id) => Number.isFinite(id) && id > 0);
  if (validIds.length === 0) return;
  const nowMs = Date.now();
  const entries = validIds.map((id) => ({ id, ts: nowMs }));
  await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(TG_ADMIN_SESSION_DOC)
    .set(
      {
        trackedBotMessages: admin.firestore.FieldValue.arrayUnion(...entries),
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    )
    .catch(() => {});
}

async function sendTelegramMessageTracked(db, chatId, text, replyMarkup = null, trackForAdmin = false) {
  const token = getTelegramToken();
  if (!token || !chatId) return null;
  const payload = {
    chat_id: chatId.toString().trim(),
    text,
    parse_mode: "HTML",
  };
  if (replyMarkup) payload.reply_markup = replyMarkup;
  const res = await axios.post(`https://api.telegram.org/bot${token}/sendMessage`, payload, {
    timeout: 15000,
  });
  const msgId = res.data?.result?.message_id || null;
  if (trackForAdmin && msgId) {
    await trackAdminBotMessages(db, [msgId]);
  }
  return msgId;
}

async function sendTelegramPhotoTracked(db, chatId, photoFileId, caption, replyMarkup = null, trackForAdmin = false) {
  const token = getTelegramToken();
  if (!token || !chatId || !photoFileId) return null;
  const payload = {
    chat_id: chatId.toString().trim(),
    photo: photoFileId,
    caption: (caption || "").toString().slice(0, 1020),
    parse_mode: "HTML",
  };
  if (replyMarkup) payload.reply_markup = replyMarkup;
  const res = await axios.post(`https://api.telegram.org/bot${token}/sendPhoto`, payload, {
    timeout: 20000,
  });
  const msgId = res.data?.result?.message_id || null;
  if (trackForAdmin && msgId) {
    await trackAdminBotMessages(db, [msgId]);
  }
  return msgId;
}

async function editTelegramCardMessage(chatId, messageId, isPhoto, captionOrText, replyMarkup = null) {
  const token = getTelegramToken();
  if (!token || !chatId || !messageId) return false;

  const endpoint = isPhoto ? "editMessageCaption" : "editMessageText";
  const payload = {
    chat_id: chatId.toString().trim(),
    message_id: Number(messageId),
    parse_mode: "HTML",
    ...(isPhoto
      ? { caption: (captionOrText || "").toString().slice(0, 1020) }
      : { text: (captionOrText || "").toString().slice(0, 4000) }),
  };
  if (replyMarkup !== null) {
    payload.reply_markup = replyMarkup;
  }

  try {
    await axios.post(`https://api.telegram.org/bot${token}/${endpoint}`, payload, { timeout: 15000 });
    return true;
  } catch (err) {
    const desc = (err.response?.data?.description || "").toString().toLowerCase();
    if (desc.includes("message is not modified")) return true;
    return false;
  }
}

async function deleteTelegramMessageSafe(chatId, messageId) {
  const token = getTelegramToken();
  if (!token || !chatId || !messageId) return false;
  try {
    await axios.post(
      `https://api.telegram.org/bot${token}/deleteMessage`,
      { chat_id: chatId.toString().trim(), message_id: Number(messageId) },
      { timeout: 10000 }
    );
    return true;
  } catch (_) {
    return false;
  }
}

async function getOnDemandMainConfig(db) {
  const cfgSnap = await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(ON_DEMAND_COLLECTIONS.mainConfigDoc)
    .get();
  return cfgSnap.exists ? cfgSnap.data() || {} : {};
}

async function getActiveSuppliersList(db) {
  const snap = await db.collection(ON_DEMAND_COLLECTIONS.suppliers).get();
  return snap.docs
    .map((d) => ({ id: d.id, ...(d.data() || {}) }))
    .filter((s) => s.isArchived !== true && s.isActive !== false)
    .sort((a, b) => (a.name || "").localeCompare(b.name || "", "ar"));
}

async function getAdminBotSession(db) {
  const snap = await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(TG_ADMIN_SESSION_DOC)
    .get();
  return snap.exists ? snap.data() || {} : {};
}

async function setAdminActiveSupplier(db, supplier) {
  await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(TG_ADMIN_SESSION_DOC)
    .set(
      {
        activeSupplierId: supplier ? supplier.id : "",
        activeSupplierName: supplier ? (supplier.name || "").toString().trim() : "",
        activeSupplierSetAtMs: supplier ? Date.now() : 0,
        batchCounter: 0,
        activeProcessingCount: 0,
        awaitingPriceEdit: admin.firestore.FieldValue.delete(),
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    );
}

async function nextAdminBatchNumber(db) {
  const ref = db.collection(ON_DEMAND_COLLECTIONS.settings).doc(TG_ADMIN_SESSION_DOC);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const nextNum = Number(snap.data()?.batchCounter || 0) + 1;
    tx.set(
      ref,
      {
        batchCounter: nextNum,
        activeSupplierSetAtMs: Date.now(),
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    );
    return nextNum;
  });
}

async function markBatchProcessingStart(db, supplier) {
  const ref = db.collection(ON_DEMAND_COLLECTIONS.settings).doc(TG_ADMIN_SESSION_DOC);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const cur = Math.max(0, Number(snap.data()?.activeProcessingCount || 0));
    tx.set(
      ref,
      {
        activeProcessingCount: cur + 1,
        lastBatchSupplierId: supplier.id,
        lastBatchSupplierName: (supplier.name || "").toString().trim(),
        lastBatchActivityMs: Date.now(),
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    );
  });
}

async function markBatchProcessingFinishAndNotifyIfDone(db, adminChatId, supplier) {
  const ref = db.collection(ON_DEMAND_COLLECTIONS.settings).doc(TG_ADMIN_SESSION_DOC);
  const finishToken = `${Date.now()}_${crypto.randomBytes(3).toString("hex")}`;

  const state = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const cur = Math.max(0, Number(snap.data()?.activeProcessingCount || 0));
    const remaining = Math.max(0, cur - 1);
    const batchCount = Number(snap.data()?.batchCounter || 0);
    tx.set(
      ref,
      {
        activeProcessingCount: remaining,
        lastFinishToken: finishToken,
        lastBatchActivityMs: Date.now(),
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    );
    return { remaining, batchCount };
  });

  if (state.remaining !== 0 || !adminChatId || state.batchCount < 2) return;

  await new Promise((resolve) => setTimeout(resolve, 4500));

  const latestSnap = await ref.get();
  const latest = latestSnap.data() || {};
  if (
    Number(latest.activeProcessingCount || 0) !== 0 ||
    latest.lastFinishToken !== finishToken
  ) {
    return;
  }

  const finalBatchCount = Number(latest.batchCounter || 0);
  if (finalBatchCount < 2) return;

  const snap = await db
    .collection(ON_DEMAND_COLLECTIONS.staging)
    .where("status", "==", "pending")
    .get();
  const supDocs = snap.docs.filter((d) => (d.data()?.supplierId || "") === supplier.id);

  let readyCount = 0;
  let missingPriceCount = 0;
  let quarantineCount = 0;
  let aiFailedCount = 0;
  for (const doc of supDocs) {
    const it = doc.data() || {};
    if (Number(it.aiConfidenceScore ?? 0) <= 0) aiFailedCount++;
    else if (it.type === "quarantinePriceAnomaly") quarantineCount++;
    else if (Number(it.extractedWholesalePrice ?? 0) <= 0 || !(it.selectedName || "").toString().trim()) {
      missingPriceCount++;
    } else {
      readyCount++;
    }
  }

  const doneMsg =
    `🎉 <b>انتهى تحليل الدفعة بالكامل — ${escapeHtml(supplier.name || "")}</b>\n` +
    `-----------------\n` +
    `• إجمالي صور الدفعة: <b>${finalBatchCount}</b> منتج\n` +
    `• ✅ جاهز للاعتماد الآن: <b>${readyCount}</b>\n` +
    `${missingPriceCount > 0 ? `• ⚠️ بدون سعر جملة: <b>${missingPriceCount}</b>\n` : ""}` +
    `${quarantineCount > 0 ? `• 🛑 حجر صحي فرق سعر: <b>${quarantineCount}</b>\n` : ""}` +
    `${aiFailedCount > 0 ? `• ❌ فشل تحليل AI: <b>${aiFailedCount}</b>\n` : ""}` +
    `-----------------\n` +
    `احذف أي صنف لا تريده من الكروت بالأعلى ثم اضغط «اعتماد الكل»:`;

  await sendTelegramMessageTracked(
    db,
    adminChatId,
    doneMsg,
    {
      inline_keyboard: [
        [
          { text: `✅ اعتماد الكل الآن (${readyCount})`, callback_data: "od_adm_appall" },
          { text: "🧹 تنظيف الشات", callback_data: "od_adm_clean" },
        ],
      ],
    },
    true
  ).catch(() => {});
}

function buildSuppliersKeyboard(suppliers, callbackPrefix) {
  const rows = [];
  for (let i = 0; i < suppliers.length; i += 2) {
    rows.push(
      suppliers.slice(i, i + 2).map((s) => ({
        text: `🏪 ${(s.name || "مورد").toString().slice(0, 24)}`,
        callback_data: `${callbackPrefix}:${s.id}`,
      }))
    );
  }
  return { inline_keyboard: rows };
}

function extractForwardHints(message) {
  const ids = new Set();
  const usernames = new Set();
  const titles = new Set();
  const addVal = (set, v) => {
    const clean = (v ?? "").toString().trim();
    if (clean) set.add(clean);
  };

  const origin = message.forward_origin;
  if (origin && typeof origin === "object") {
    if (origin.chat) {
      addVal(ids, origin.chat.id);
      addVal(usernames, (origin.chat.username || "").replace(/^@/, "").toLowerCase());
      addVal(titles, origin.chat.title);
    }
    if (origin.sender_chat) {
      addVal(ids, origin.sender_chat.id);
      addVal(usernames, (origin.sender_chat.username || "").replace(/^@/, "").toLowerCase());
      addVal(titles, origin.sender_chat.title);
    }
    if (origin.sender_user) {
      addVal(ids, origin.sender_user.id);
      addVal(usernames, (origin.sender_user.username || "").replace(/^@/, "").toLowerCase());
      addVal(titles, `${origin.sender_user.first_name || ""} ${origin.sender_user.last_name || ""}`.trim());
    }
    if (origin.sender_user_name) addVal(titles, origin.sender_user_name);
  }
  if (message.forward_from_chat) {
    addVal(ids, message.forward_from_chat.id);
    addVal(usernames, (message.forward_from_chat.username || "").replace(/^@/, "").toLowerCase());
    addVal(titles, message.forward_from_chat.title);
  }
  if (message.forward_from) {
    addVal(ids, message.forward_from.id);
    addVal(usernames, (message.forward_from.username || "").replace(/^@/, "").toLowerCase());
    addVal(titles, `${message.forward_from.first_name || ""} ${message.forward_from.last_name || ""}`.trim());
  }
  return { ids: [...ids], usernames: [...usernames], titles: [...titles] };
}

function matchSupplierFromForward(suppliers, hints) {
  if (!hints || (hints.ids.length === 0 && hints.usernames.length === 0 && hints.titles.length === 0)) {
    return null;
  }
  for (const s of suppliers) {
    const chId = (s.telegramSourceChannelId || "").toString().trim();
    const chatId = (s.telegramChatId || "").toString().trim();
    const cleanChUser = chId.replace(/^@/, "").toLowerCase();
    if (
      (chId && hints.ids.includes(chId)) ||
      (chatId && hints.ids.includes(chatId)) ||
      (cleanChUser && hints.usernames.includes(cleanChUser))
    ) {
      return s;
    }
  }
  for (const s of suppliers) {
    const sName = (s.name || "").toString().trim().toLowerCase();
    if (sName.length < 3) continue;
    for (const t of hints.titles) {
      const tLow = t.toLowerCase();
      if (tLow === sName || tLow.includes(sName) || sName.includes(tLow)) return s;
    }
  }
  return null;
}

function extractPhotoPayloadFromMessage(message) {
  let fileId = "";
  let fileUniqueId = "";
  let fileSize = 0;
  let isDocument = false;

  if (Array.isArray(message.photo) && message.photo.length > 0) {
    const best = message.photo[message.photo.length - 1];
    fileId = best.file_id || "";
    fileUniqueId = best.file_unique_id || fileId;
    fileSize = Number(best.file_size || 0);
  } else if (message.document && (message.document.mime_type || "").toString().startsWith("image/")) {
    fileId = message.document.file_id || "";
    fileUniqueId = message.document.file_unique_id || fileId;
    fileSize = Number(message.document.file_size || 0);
    isDocument = true;
  }

  return {
    fileId,
    fileUniqueId,
    fileSize,
    isDocument,
    rawCaption: (message.caption || "").toString().trim().slice(0, 600),
  };
}

function extractPdfPayloadFromMessage(message) {
  const doc = message.document;
  if (!doc || !doc.file_id) return null;
  const mime = (doc.mime_type || "").toString().toLowerCase();
  const fileName = (doc.file_name || "").toString().trim();
  const isPdf = mime === "application/pdf" || fileName.toLowerCase().endsWith(".pdf");
  if (!isPdf) return null;

  return {
    fileId: doc.file_id,
    fileUniqueId: doc.file_unique_id || doc.file_id,
    fileSize: Number(doc.file_size || 0),
    fileName: fileName || "catalog.pdf",
    rawCaption: (message.caption || "").toString().trim().slice(0, 600),
  };
}

function looksLikePriceListText(rawText) {
  const clean = normalizeArabicDigits(rawText).trim();
  if (clean.length < 10 || clean.startsWith("/")) return false;
  const hasPriceDigits = /\d{2,}/.test(clean);
  if (!hasPriceDigits) return false;
  const lineCount = clean.split(/\r?\n/).filter((l) => l.trim().length > 0).length;
  if (lineCount >= 2) return true;
  const words = clean.split(/\s+/).filter(Boolean);
  return words.length >= 3;
}

async function generateQuickDescriptionAr(productName, apiKey) {
  if (!apiKey || !productName) return "";
  try {
    const promptText = `اكتب وصف تسويقي احترافي وجذاب باللغة العربية لمنتج اسمه "${productName}". الوصف يكون في حدود 3 سطور، يبرز مميزات المنتج ويقنع العميل بالشراء، بدون ذكر أي أسعار أو أسماء موردين أو أرقام فواتير.`;
    const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;
    const res = await axios.post(
      url,
      { contents: [{ parts: [{ text: promptText }] }] },
      { headers: { "Content-Type": "application/json" }, timeout: 25000 }
    );
    return (res.data?.candidates?.[0]?.content?.parts?.[0]?.text || "").trim();
  } catch (_) {
    return "";
  }
}

function buildStagingCardCaption(item, marketSnapshot = null, finalStatusLine = "") {
  const itemNumber = Number(item.telegramItemNumber || 0);
  const numberLabel = itemNumber > 0 ? ` #${itemNumber}` : "";
  const aiFailed = Number(item.aiConfidenceScore ?? 0) <= 0;
  const wholesale = odRoundMoney(item.extractedWholesalePrice || 0);
  const selling = odRoundMoney(item.calculatedSellingPrice || 0);
  const prevWholesale = odRoundMoney(item.previousWholesalePrice || 0);

  if (aiFailed) {
    return (
      `⚠️ <b>منتج${numberLabel} — يحتاج مراجعة يدوية</b>\n` +
      `🏪 المورد: <b>${escapeHtml(item.supplierName || "")}</b>\n` +
      `السبب: ${escapeHtml(item.notes || "تعذر التحليل")}`
    );
  }

  let statusTag = "🆕 منتج جديد";
  if (item.type === "priceUpdate") statusTag = `🔄 تحديث سعر (السابق: ${prevWholesale} ج)`;
  else if (item.type === "quarantinePriceAnomaly") {
    statusTag = `⚠️ حجر صحي: فرق سعر كبير (السابق: ${prevWholesale} ج)`;
  } else if (item.type === "duplicateCandidate") {
    statusTag = `🔗 مورد بديل (${escapeHtml(item.matchedExistingProductName || "")})`;
  }

  let text =
    `📦 <b>منتج${numberLabel}</b> — 🏪 <b>${escapeHtml(item.supplierName || "")}</b>` +
    `${item.autoDetectedSource ? " <i>(تلقائي)</i>" : ""}\n` +
    `📌 ${statusTag}\n` +
    `-----------------\n` +
    `• الاسم: <b>${escapeHtml(item.selectedName || "")}</b>\n` +
    `${item.brand ? `• الماركة: <b>${escapeHtml(item.brand)}</b>` : ""}` +
    `${item.brand && item.modelNumber ? " | " : ""}` +
    `${item.modelNumber ? `الموديل: <b>${escapeHtml(item.modelNumber)}</b>` : ""}` +
    `${item.brand || item.modelNumber ? "\n" : ""}` +
    `• القسم: <b>${escapeHtml(item.suggestedCategory || "Uncategorized")}</b> / ${escapeHtml(item.suggestedSubCategory || "Uncategorized")}\n` +
    `• الجملة: <b>${wholesale > 0 ? `${wholesale} ج.م` : "غير مكتوب"}</b>` +
    `${selling > 0 ? ` | بيعك: <b>${selling} ج.م</b>` : ""}`;

  if (marketSnapshot) {
    const stores = Array.isArray(marketSnapshot.stores) ? marketSnapshot.stores : [];
    const foundCount = Number(marketSnapshot.foundCount || stores.length || 0);
    const searchQ = (marketSnapshot.query || "").toString().trim();

    text += `\n-----------------`;
    if (searchQ) {
      text += `\n🔎 <i>بحث السوق: ${escapeHtml(searchQ)}</i>`;
    }

    if (foundCount > 0) {
      if (foundCount === 1) {
        const only = stores[0];
        text += `\n📊 <b>السوق (متجر واحد):</b> ${escapeHtml(only.store)} بـ <b>${only.price} ج</b>`;
      } else {
        const topStores = stores
          .slice(0, 4)
          .map((s) => `${escapeHtml(s.store)}: <b>${s.price}</b>`)
          .join(" • ");
        text +=
          `\n📊 <b>السوق (${foundCount} متاجر):</b> أقل <b>${marketSnapshot.minPrice}</b> | أعلى <b>${marketSnapshot.maxPrice}</b> | متوسط <b>${marketSnapshot.avgPrice}</b> ج` +
          `\n🏪 ${topStores}`;
      }

      const compPrice = odRoundMoney(marketSnapshot.recommendedCompetitivePrice || 0);
      const isBelow = marketSnapshot.isMarketBelowProfitable === true;

      if (isBelow) {
        text += `\n⚠️ <b>تنبيه:</b> سعر المتاجر (${marketSnapshot.maxPrice} ج) أقل من سعرك المربح (${selling} ج) — راجع الجملة أو الموديل.`;
      } else if (compPrice > 0) {
        const estProfit = wholesale > 0 && compPrice > wholesale ? odRoundMoney(compPrice - wholesale) : 0;
        text += `\n🎯 <b>السعر التنافسي المقترح: ${compPrice} ج</b>${estProfit > 0 ? ` (ربح ~${estProfit} ج)` : ""}`;
      }
    } else {
      text += `\n📊 <b>السوق:</b> لم تتوفر أسعار قطاعي مطابقة لهذا الموديل حالياً.`;
    }
  }

  if (finalStatusLine) {
    text += `\n-----------------\n${finalStatusLine}`;
  }

  return text.slice(0, 1020);
}

function buildStagingCardKeyboard(item, stagingId, marketSnapshot = null) {
  const aiFailed = Number(item.aiConfidenceScore ?? 0) <= 0;
  const wholesale = odRoundMoney(item.extractedWholesalePrice || 0);
  const selling = odRoundMoney(item.calculatedSellingPrice || 0);
  const hasMatch = Boolean((item.matchedExistingProductId || "").toString().trim());

  const row1 = [];
  if (!aiFailed && wholesale > 0) {
    if (hasMatch) {
      row1.push({
        text: item.isSameSupplierMatch ? `🔄 تحديث (${selling} ج)` : `🔗 دمج (${selling} ج)`,
        callback_data: `od_stg_mrg:${stagingId}`,
      });
    } else {
      row1.push({
        text: `✅ اعتماد (${selling} ج)`,
        callback_data: `od_stg_ok:${stagingId}`,
      });
    }
  }
  row1.push({ text: "🗑️ رفض وحذف", callback_data: `od_stg_no:${stagingId}` });

  const rows = [row1];

  const compPrice = odRoundMoney(marketSnapshot?.recommendedCompetitivePrice || 0);
  const isBelow = marketSnapshot?.isMarketBelowProfitable === true;
  if (!aiFailed && !isBelow && wholesale > 0 && compPrice > wholesale && compPrice !== selling) {
    rows.push([
      {
        text: `🎯 اعتماد بالسعر التنافسي (${compPrice} ج)`,
        callback_data: `od_stg_cmp:${stagingId}:${Math.round(compPrice)}`,
      },
    ]);
  }

  if (!aiFailed) {
    rows.push([
      { text: "✏️ تعديل الجملة", callback_data: `od_stg_ep:${stagingId}` },
      {
        text: marketSnapshot ? "🔄 تحديث السوق" : "🔍 أسعار السوق",
        callback_data: `od_stg_mkt:${stagingId}`,
      },
    ]);
  }

  return { inline_keyboard: rows };
}

// =======================================================
// حفظ دفعة أصناف مستخرجة من PDF أو قائمة أسعار نصية + إرسال كروت أو تقرير مجمّع
// =======================================================
async function saveBulkExtractedItemsAndNotify({
  db,
  supplier,
  extractedItems,
  sourceLabel,
  batchPrefix,
  rawNote = "",
  replyChatId,
  adminChatId,
  isSentByAdmin,
  autoDetectedSource = false,
}) {
  const supplierId = supplier.id;
  const targetAdminChat = isSentByAdmin ? replyChatId : adminChatId;
  const config = await getOnDemandMainConfig(db);
  const maxChangePct = Number(config.priceSanityMaxChangePercent ?? 25);
  const nowTs = admin.firestore.Timestamp.now();
  const batchId = `${batchPrefix}_${Date.now()}_${crypto.randomBytes(2).toString("hex")}`;

  const [prodSnap, pendingStgSnap] = await Promise.all([
    db.collection(ON_DEMAND_COLLECTIONS.products).get(),
    db.collection(ON_DEMAND_COLLECTIONS.staging).where("status", "==", "pending").get(),
  ]);

  const productsByNormKey = new Map();
  const productsByName = new Map();
  for (const d of prodSnap.docs) {
    const pd = d.data() || {};
    if (pd.isArchived === true) continue;
    if (pd.normalizedMatchKey) productsByNormKey.set(pd.normalizedMatchKey, { id: d.id, data: pd });
    const lowName = (pd.name || "").toString().trim().toLowerCase();
    if (lowName) productsByName.set(lowName, { id: d.id, data: pd });
  }

  const activeHashes = new Set();
  for (const d of pendingStgSnap.docs) {
    const sd = d.data() || {};
    if (sd.supplierId === supplierId && sd.messageHash) {
      activeHashes.add(sd.messageHash);
    }
  }

  const createdDocs = [];
  let skippedDuplicates = 0;
  let readyCount = 0;
  let missingPriceCount = 0;
  let quarantineCount = 0;

  for (let i = 0; i < extractedItems.length; i++) {
    const aiItem = extractedItems[i];
    const selectedName = (aiItem.nameSuggestions?.[0] || aiItem.nameAr || aiItem.nameEn || "").trim();
    if (!selectedName) continue;

    const brand = (aiItem.brand || "").trim();
    const modelNumber = (aiItem.modelNumber || "").trim();
    const normKey = odNormalizeKey(brand, modelNumber);
    const wholesale = odRoundMoney(aiItem.extractedWholesalePrice || 0);
    const msgHash = odComputeHash(
      `${batchPrefix}|${supplierId}|${normKey || selectedName.toLowerCase()}|${wholesale}`
    );

    if (activeHashes.has(msgHash)) {
      skippedDuplicates++;
      continue;
    }
    activeHashes.add(msgHash);

    const matched =
      (normKey && productsByNormKey.get(normKey)) ||
      productsByName.get(selectedName.toLowerCase()) ||
      null;

    let itemType = "newItem";
    let previousWholesale = 0;
    let isSameSupplierMatch = false;

    if (matched) {
      const pd = matched.data || {};
      itemType = "duplicateCandidate";
      const existingOffer = (Array.isArray(pd.supplierOffers) ? pd.supplierOffers : []).find(
        (o) => o.supplierId === supplierId
      );
      if (existingOffer) {
        isSameSupplierMatch = true;
        previousWholesale = Number(existingOffer.wholesalePrice || 0);
        const isAnomaly =
          previousWholesale > 0 &&
          wholesale > 0 &&
          (Math.abs(wholesale - previousWholesale) / previousWholesale) * 100 > maxChangePct;
        itemType = isAnomaly ? "quarantinePriceAnomaly" : "priceUpdate";
      }
    }

    const calculatedSelling =
      wholesale > 0
        ? odCalculateSelling(
            wholesale,
            config,
            supplier.customProfitPercent ?? null,
            supplier.customMinProfitFloorEgp ?? null
          )
        : 0;

    if (itemType === "quarantinePriceAnomaly") quarantineCount++;
    else if (wholesale <= 0) missingPriceCount++;
    else readyCount++;

    const docRef = db.collection(ON_DEMAND_COLLECTIONS.staging).doc();
    const docData = {
      id: docRef.id,
      batchId,
      type: itemType,
      status: "pending",
      supplierId,
      supplierName: supplier.name || "",
      sourceType: "telegramBot",
      rawCaption: rawNote.slice(0, 600),
      messageHash: msgHash,
      sourceImageUrl: "",
      extraSourceImages: [],
      cleanImages: [],
      aiNameSuggestions: aiItem.nameSuggestions || [selectedName],
      selectedName,
      selectedNameAr: aiItem.nameAr || selectedName,
      selectedNameEn: aiItem.nameEn || selectedName,
      brand,
      modelNumber,
      normalizedMatchKey: normKey,
      suggestedCategory: aiItem.mainCategory || "Uncategorized",
      suggestedSubCategory: aiItem.subCategory || "Uncategorized",
      aiGeneratedDescription: "",
      extractedWholesalePrice: wholesale,
      previousWholesalePrice: previousWholesale,
      calculatedSellingPrice: calculatedSelling,
      aiConfidenceScore: aiItem.confidence ?? 0.88,
      matchedExistingProductId: matched ? matched.id : "",
      matchedExistingProductName: matched ? matched.data?.name || "" : "",
      matchedExistingBestWholesale: matched ? Number(matched.data?.cachedBestWholesalePrice || 0) : 0,
      isSameSupplierMatch,
      autoDetectedSource,
      telegramItemNumber: i + 1,
      notes: sourceLabel,
      createdAt: nowTs,
      updatedAt: nowTs,
    };

    createdDocs.push({ ref: docRef, data: docData });
  }

  for (let i = 0; i < createdDocs.length; i += 400) {
    const chunk = createdDocs.slice(i, i + 400);
    const batch = db.batch();
    for (const entry of chunk) {
      batch.set(entry.ref, entry.data);
    }
    await batch.commit();
  }

  if (!isSentByAdmin) {
    await sendTelegramMessage(
      replyChatId,
      `✅ تم استلام <b>${escapeHtml(sourceLabel)}</b> وإرسال <b>${createdDocs.length}</b> صنف لإدارة <b>RAMY STORE</b>.`
    ).catch(() => {});
  }

  if (!targetAdminChat) return;

  if (createdDocs.length === 0) {
    await sendTelegramMessageTracked(
      db,
      targetAdminChat,
      skippedDuplicates > 0
        ? `ℹ️ جميع الأصناف في <b>${escapeHtml(sourceLabel)}</b> (${skippedDuplicates} صنف) موجودة بالفعل في صندوق المراجعة للمورد <b>${escapeHtml(supplier.name || "")}</b>.`
        : `⚠️ لم يتم استخراج أصناف جديدة من <b>${escapeHtml(sourceLabel)}</b>.`,
      ADMIN_REPLY_KEYBOARD,
      true
    ).catch(() => {});
    return;
  }

  if (createdDocs.length <= 6) {
    for (const entry of createdDocs) {
      const caption = buildStagingCardCaption(entry.data, null);
      const kb = buildStagingCardKeyboard(entry.data, entry.ref.id, null);
      const sentMsgId = await sendTelegramMessageTracked(
        db,
        targetAdminChat,
        caption,
        kb,
        true
      ).catch(() => null);
      if (sentMsgId) {
        await entry.ref
          .update({
            telegramCardChatId: targetAdminChat,
            telegramCardMessageId: sentMsgId,
            telegramCardIsPhoto: false,
          })
          .catch(() => {});
      }
    }
    if (skippedDuplicates > 0) {
      await sendTelegramMessageTracked(
        db,
        targetAdminChat,
        `ℹ️ تم تخطّي <b>${skippedDuplicates}</b> صنف مكرر موجود بالفعل في الصندوق.`,
        ADMIN_REPLY_KEYBOARD,
        true
      ).catch(() => {});
    }
    return;
  }

  const previewLines = createdDocs.slice(0, 18).map((entry, idx) => {
    const it = entry.data;
    const icon =
      it.type === "quarantinePriceAnomaly"
        ? "🛑"
        : it.extractedWholesalePrice <= 0
        ? "⚠️"
        : it.matchedExistingProductId
        ? "🔄"
        : "✅";
    const priceStr =
      it.extractedWholesalePrice > 0
        ? `جملة <b>${it.extractedWholesalePrice}</b> ← بيع <b>${it.calculatedSellingPrice}</b> ج`
        : "بدون سعر";
    return `${idx + 1}. ${icon} ${escapeHtml(it.selectedName.slice(0, 38))} (${priceStr})`;
  });

  const extraLine =
    createdDocs.length > 18
      ? `\n<i>... و ${createdDocs.length - 18} صنف آخر جاهز للمراجعة في صندوق الاستيراد بالتطبيق</i>`
      : "";

  const summaryMsg =
    `📑 <b>تم تحليل ${escapeHtml(sourceLabel)} — 🏪 ${escapeHtml(supplier.name || "")}</b>\n` +
    `-----------------\n` +
    `• إجمالي الأصناف المضافة للصندوق: <b>${createdDocs.length}</b>\n` +
    `• ✅ جاهز للاعتماد الفوري: <b>${readyCount}</b>\n` +
    `${missingPriceCount > 0 ? `• ⚠️ بدون سعر جملة: <b>${missingPriceCount}</b>\n` : ""}` +
    `${quarantineCount > 0 ? `• 🛑 حجر صحي فرق سعر: <b>${quarantineCount}</b>\n` : ""}` +
    `${skippedDuplicates > 0 ? `• 🔁 مكرر تم تخطّيه: <b>${skippedDuplicates}</b>\n` : ""}` +
    `-----------------\n` +
    `${previewLines.join("\n")}${extraLine}`;

  const inlineRows = [];
  if (readyCount > 0) {
    inlineRows.push([
      {
        text: `✅ اعتماد الجاهز الآن (${readyCount})`,
        callback_data: `od_adm_appbatch:${batchId}`,
      },
    ]);
  }
  inlineRows.push([
    { text: "🗑️ رفض هذه الدفعة", callback_data: `od_adm_rejbatch:${batchId}` },
    { text: "🏪 تغيير المورد", callback_data: "od_adm_menu" },
  ]);

  await sendTelegramMessageTracked(
    db,
    targetAdminChat,
    summaryMsg,
    { inline_keyboard: inlineRows },
    true
  ).catch(() => {});
}

async function processTelegramPdfForSupplier({
  db,
  supplier,
  fileId,
  fileUniqueId,
  fileSize,
  fileName,
  rawCaption,
  replyChatId,
  adminChatId,
  isSentByAdmin,
  autoDetectedSource = false,
}) {
  const token = getTelegramToken();
  const apiKey = (process.env.GEMINI_API_KEY || "").trim();

  if (fileSize > 15 * 1024 * 1024) {
    await sendTelegramMessageTracked(
      db,
      replyChatId,
      "⚠️ حجم ملف الـ PDF أكبر من 15 ميجابايت، يرجى تقسيمه أو ضغطه أولاً.",
      null,
      isSentByAdmin
    ).catch(() => {});
    return;
  }

  if (!apiKey) {
    await sendTelegramMessageTracked(
      db,
      replyChatId,
      "⚠️ مفتاح الذكاء الاصطناعي غير متوفر حالياً لقراءة ملف الـ PDF.",
      null,
      isSentByAdmin
    ).catch(() => {});
    return;
  }

  const statusMsgId = await sendTelegramMessageTracked(
    db,
    replyChatId,
    `⏳ جاري قراءة وتحليل ملف <b>${escapeHtml(fileName || "PDF")}</b> للمورد <b>${escapeHtml(supplier.name || "")}</b>...`,
    null,
    isSentByAdmin
  ).catch(() => null);

  try {
    const fileInfoRes = await axios.get(`https://api.telegram.org/bot${token}/getFile`, {
      params: { file_id: fileId },
      timeout: 15000,
    });
    const tgFilePath = fileInfoRes.data?.result?.file_path;
    if (!tgFilePath) throw new Error("تعذر جلب مسار ملف الـ PDF من تليجرام");

    const pdfRes = await axios.get(`https://api.telegram.org/file/bot${token}/${tgFilePath}`, {
      responseType: "arraybuffer",
      timeout: 45000,
      maxContentLength: 15 * 1024 * 1024,
    });
    const pdfBuffer = Buffer.from(pdfRes.data);
    if (pdfBuffer.length === 0) throw new Error("ملف الـ PDF فارغ");

    const extractedItems = await analyzeCatalogPdfWithGemini({
      base64Pdf: pdfBuffer.toString("base64"),
      fileName,
      rawCaption,
      supplierName: supplier.name || "",
      apiKey,
    });

    if (statusMsgId) {
      await deleteTelegramMessageSafe(replyChatId, statusMsgId);
    }

    if (extractedItems.length === 0) {
      await sendTelegramMessageTracked(
        db,
        replyChatId,
        `⚠️ لم أجد أصنافاً واضحة بأسعار داخل ملف <b>${escapeHtml(fileName || "PDF")}</b>.`,
        isSentByAdmin ? ADMIN_REPLY_KEYBOARD : null,
        isSentByAdmin
      ).catch(() => {});
      return;
    }

    await saveBulkExtractedItemsAndNotify({
      db,
      supplier,
      extractedItems,
      sourceLabel: `ملف PDF: ${fileName || "catalog.pdf"}`,
      batchPrefix: "tg_pdf",
      rawNote: rawCaption || `PDF: ${fileName}`,
      replyChatId,
      adminChatId,
      isSentByAdmin,
      autoDetectedSource,
    });
  } catch (err) {
    if (statusMsgId) {
      await deleteTelegramMessageSafe(replyChatId, statusMsgId);
    }
    console.error("Telegram PDF Catalog Error:", err.message);
    await sendTelegramMessageTracked(
      db,
      replyChatId,
      `❌ تعذر تحليل ملف الـ PDF: ${escapeHtml(err.message || "خطأ غير متوقع")}`,
      isSentByAdmin ? ADMIN_REPLY_KEYBOARD : null,
      isSentByAdmin
    ).catch(() => {});
  }
}

async function processTelegramTextCatalogForSupplier({
  db,
  supplier,
  rawText,
  replyChatId,
  adminChatId,
  isSentByAdmin,
  autoDetectedSource = false,
}) {
  const apiKey = (process.env.GEMINI_API_KEY || "").trim();
  if (!apiKey) return;

  const statusMsgId = await sendTelegramMessageTracked(
    db,
    replyChatId,
    `⏳ جاري تحليل قائمة الأسعار النصية للمورد <b>${escapeHtml(supplier.name || "")}</b>...`,
    null,
    isSentByAdmin
  ).catch(() => null);

  try {
    const { isCatalog, items } = await analyzeCatalogTextListWithGemini({
      rawText,
      supplierName: supplier.name || "",
      apiKey,
    });

    if (statusMsgId) {
      await deleteTelegramMessageSafe(replyChatId, statusMsgId);
    }

    if (!isCatalog || items.length === 0) {
      await sendTelegramMessageTracked(
        db,
        replyChatId,
        "ℹ️ الرسالة النصية لا تحتوي على قائمة أسعار واضحة. أرسل قائمة منتجات بأسعارها أو صورة/ملف PDF للكتالوج.",
        isSentByAdmin ? ADMIN_REPLY_KEYBOARD : null,
        isSentByAdmin
      ).catch(() => {});
      return;
    }

    await saveBulkExtractedItemsAndNotify({
      db,
      supplier,
      extractedItems: items,
      sourceLabel: "قائمة أسعار نصية",
      batchPrefix: "tg_txt",
      rawNote: rawText.slice(0, 600),
      replyChatId,
      adminChatId,
      isSentByAdmin,
      autoDetectedSource,
    });
  } catch (err) {
    if (statusMsgId) {
      await deleteTelegramMessageSafe(replyChatId, statusMsgId);
    }
    console.error("Telegram Text Catalog Error:", err.message);
    await sendTelegramMessageTracked(
      db,
      replyChatId,
      `❌ تعذر تحليل قائمة الأسعار النصية: ${escapeHtml(err.message || "خطأ غير متوقع")}`,
      isSentByAdmin ? ADMIN_REPLY_KEYBOARD : null,
      isSentByAdmin
    ).catch(() => {});
  }
}

async function processTelegramPhotoForSupplier({
  db,
  supplier,
  fileId,
  fileUniqueId,
  fileSize,
  isDocument = false,
  rawCaption,
  replyChatId,
  adminChatId,
  isSentByAdmin,
  autoDetectedSource = false,
}) {
  const token = getTelegramToken();
  const apiKey = (process.env.GEMINI_API_KEY || "").trim();
  const supplierId = supplier.id;
  const targetAdminChat = isSentByAdmin ? replyChatId : adminChatId;

  if (fileSize > 8 * 1024 * 1024) {
    await sendTelegramMessageTracked(
      db,
      replyChatId,
      "⚠️ حجم الصورة أكبر من 8 ميجابايت، يرجى إرسالها بحجم أصغر.",
      null,
      isSentByAdmin
    ).catch(() => {});
    return;
  }

  const messageHash = odComputeHash(`tg|${supplierId}|${fileUniqueId}|${rawCaption}`);
  if (await isStagingHashActive(db, messageHash)) {
    await sendTelegramMessageTracked(
      db,
      replyChatId,
      `ℹ️ هذه الصورة موجودة بالفعل في صندوق المراجعة للمورد <b>${escapeHtml(supplier.name || "")}</b> (تم تخطّي التكرار).`,
      null,
      isSentByAdmin
    ).catch(() => {});
    return;
  }

  if (targetAdminChat) {
    await markBatchProcessingStart(db, supplier).catch(() => {});
  }

  try {
    const fileInfoRes = await axios.get(`https://api.telegram.org/bot${token}/getFile`, {
      params: { file_id: fileId },
      timeout: 15000,
    });
    const tgFilePath = fileInfoRes.data?.result?.file_path;
    if (!tgFilePath) throw new Error("تعذر جلب مسار الصورة من تليجرام");

    const imgRes = await axios.get(`https://api.telegram.org/file/bot${token}/${tgFilePath}`, {
      responseType: "arraybuffer",
      timeout: 25000,
      maxContentLength: 8 * 1024 * 1024,
    });
    const imgBuffer = Buffer.from(imgRes.data);
    if (imgBuffer.length === 0 || imgBuffer.length > 8 * 1024 * 1024) {
      throw new Error("ملف الصورة غير صالح أو يتجاوز الحد المسموح");
    }

    const bucket = admin.storage().bucket();
    const safeUid = fileUniqueId.replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 32) || "img";
    const storagePath = `on_demand_staging/${supplierId}/tg_${Date.now()}_${safeUid}.jpg`;
    const downloadToken = crypto.randomUUID();
    await bucket.file(storagePath).save(imgBuffer, {
      resumable: false,
      metadata: {
        contentType: "image/jpeg",
        metadata: { firebaseStorageDownloadTokens: downloadToken },
      },
    });
    const sourceImageUrl = `https://firebasestorage.googleapis.com/v0/b/${bucket.name}/o/${encodeURIComponent(storagePath)}?alt=media&token=${downloadToken}`;

    const config = await getOnDemandMainConfig(db);
    const maxChangePct = Number(config.priceSanityMaxChangePercent ?? 25);

    let aiData = null;
    let aiFailed = false;
    let aiErrorNote = "";
    if (apiKey) {
      try {
        aiData = await analyzeCatalogImageWithGemini({
          base64Image: imgBuffer.toString("base64"),
          rawCaption,
          supplierName: supplier.name || "",
          apiKey,
        });
      } catch (err) {
        aiFailed = true;
        aiErrorNote = `فشل تحليل AI: ${err.message || "خطأ غير متوقع"}`;
      }
    } else {
      aiFailed = true;
      aiErrorNote = "فشل تحليل AI: مفتاح Gemini غير مفعّل";
    }

    const suggestions = aiData?.nameSuggestions || [];
    const selectedName = aiFailed
      ? "فشل تحليل الـ AI — اضغط إعادة المحاولة"
      : suggestions[0] || aiData?.nameAr || aiData?.nameEn || "منتج جديد";
    const brand = aiData?.brand || "";
    const modelNumber = aiData?.modelNumber || "";
    const normKey = odNormalizeKey(brand, modelNumber);
    const extractedWholesale = aiData?.extractedWholesalePrice || 0;
    const confidence = aiFailed ? 0.0 : aiData?.confidence ?? 0.75;

    let matchedDoc = null;
    if (!aiFailed && normKey) {
      const dupSnap = await db
        .collection(ON_DEMAND_COLLECTIONS.products)
        .where("normalizedMatchKey", "==", normKey)
        .limit(3)
        .get();
      matchedDoc = dupSnap.docs.find((d) => d.data()?.isArchived !== true) || null;
    }

    let itemType = "newItem";
    let previousWholesale = 0;
    let isSameSupplierMatch = false;
    if (matchedDoc) {
      const pd = matchedDoc.data() || {};
      itemType = "duplicateCandidate";
      const existingOffer = (Array.isArray(pd.supplierOffers) ? pd.supplierOffers : []).find(
        (o) => o.supplierId === supplierId
      );
      if (existingOffer) {
        isSameSupplierMatch = true;
        previousWholesale = Number(existingOffer.wholesalePrice || 0);
        const isAnomaly =
          previousWholesale > 0 &&
          extractedWholesale > 0 &&
          (Math.abs(extractedWholesale - previousWholesale) / previousWholesale) * 100 > maxChangePct;
        itemType = isAnomaly ? "quarantinePriceAnomaly" : "priceUpdate";
      }
    }

    const calculatedSelling =
      extractedWholesale > 0
        ? odCalculateSelling(
            extractedWholesale,
            config,
            supplier.customProfitPercent ?? null,
            supplier.customMinProfitFloorEgp ?? null
          )
        : 0;

    const itemNumber = targetAdminChat ? await nextAdminBatchNumber(db).catch(() => 0) : 0;
    const nowTs = admin.firestore.Timestamp.now();
    const docRef = db.collection(ON_DEMAND_COLLECTIONS.staging).doc();

    const stagingDocData = {
      id: docRef.id,
      batchId: `tg_${Date.now()}`,
      type: itemType,
      status: "pending",
      supplierId,
      supplierName: supplier.name || "",
      sourceType: "telegramBot",
      rawCaption,
      messageHash,
      sourceImageUrl,
      extraSourceImages: [],
      cleanImages: [],
      aiNameSuggestions: suggestions.length > 0 ? suggestions : aiFailed ? [] : [selectedName],
      selectedName,
      selectedNameAr: aiFailed ? "" : aiData?.nameAr || selectedName,
      selectedNameEn: aiFailed ? "" : aiData?.nameEn || selectedName,
      brand,
      modelNumber,
      normalizedMatchKey: normKey,
      suggestedCategory: aiData?.mainCategory || "Uncategorized",
      suggestedSubCategory: aiData?.subCategory || "Uncategorized",
      aiGeneratedDescription: "",
      extractedWholesalePrice: extractedWholesale,
      previousWholesalePrice: previousWholesale,
      calculatedSellingPrice: calculatedSelling,
      aiConfidenceScore: confidence,
      matchedExistingProductId: matchedDoc ? matchedDoc.id : "",
      matchedExistingProductName: matchedDoc ? matchedDoc.data()?.name || "" : "",
      matchedExistingBestWholesale: matchedDoc ? Number(matchedDoc.data()?.cachedBestWholesalePrice || 0) : 0,
      isSameSupplierMatch,
      autoDetectedSource,
      telegramItemNumber: itemNumber,
      notes: aiErrorNote,
      createdAt: nowTs,
      updatedAt: nowTs,
    };

    await docRef.set(stagingDocData);

    if (!isSentByAdmin) {
      await sendTelegramMessage(
        replyChatId,
        aiFailed
          ? "📥 تم استلام الصورة وإرسالها لإدارة <b>RAMY STORE</b>."
          : `✅ تم استلام الكتالوج بنجاح:\n• <b>${escapeHtml(selectedName)}</b>`
      ).catch(() => {});
    }

    if (targetAdminChat) {
      const cardCaption = buildStagingCardCaption(stagingDocData, null);
      const inlineKb = buildStagingCardKeyboard(stagingDocData, docRef.id, null);

      let sentMsgId = null;
      let sentAsPhoto = false;
      if (!isDocument && fileId) {
        try {
          sentMsgId = await sendTelegramPhotoTracked(
            db,
            targetAdminChat,
            fileId,
            cardCaption,
            inlineKb,
            true
          );
          sentAsPhoto = Boolean(sentMsgId);
        } catch (_) {
          sentMsgId = null;
        }
      }
      if (!sentMsgId) {
        sentMsgId = await sendTelegramMessageTracked(
          db,
          targetAdminChat,
          cardCaption,
          inlineKb,
          true
        ).catch(() => null);
      }

      if (sentMsgId) {
        await docRef
          .update({
            telegramCardChatId: targetAdminChat,
            telegramCardMessageId: sentMsgId,
            telegramCardIsPhoto: sentAsPhoto,
          })
          .catch(() => {});
      }
    }
  } finally {
    if (targetAdminChat) {
      await markBatchProcessingFinishAndNotifyIfDone(db, targetAdminChat, supplier).catch(() => {});
    }
  }
}

async function resolveSupplierOrPromptAdmin({
  db,
  message,
  activeSuppliers,
  chatId,
  pendingEntry,
  itemLabelAr,
}) {
  if (activeSuppliers.length === 0) {
    await sendTelegramMessageTracked(
      db,
      chatId,
      "⚠️ لا يوجد موردون نشطون مسجلون في التطبيق حالياً.",
      ADMIN_REPLY_KEYBOARD,
      true
    ).catch(() => {});
    return { supplier: null, autoDetected: false };
  }

  const forwardHints = extractForwardHints(message);
  let chosenSupplier = matchSupplierFromForward(activeSuppliers, forwardHints);
  const autoDetected = Boolean(chosenSupplier);
  let sessionExpiredNote = false;

  if (!chosenSupplier) {
    const session = await getAdminBotSession(db);
    const activeId = (session.activeSupplierId || "").toString().trim();
    const setAtMs = Number(session.activeSupplierSetAtMs || 0);
    const isFresh = setAtMs > 0 && Date.now() - setAtMs <= TG_ADMIN_SESSION_IDLE_MS;

    if (activeId && isFresh) {
      chosenSupplier = activeSuppliers.find((s) => s.id === activeId) || null;
    } else if (activeId && !isFresh) {
      sessionExpiredNote = true;
      await setAdminActiveSupplier(db, null).catch(() => {});
    }
  }

  if (chosenSupplier) {
    return { supplier: chosenSupplier, autoDetected };
  }

  const pendingKey = crypto.randomBytes(4).toString("hex");
  await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(TG_ADMIN_SESSION_DOC)
    .set(
      {
        pendingPhotos: {
          [pendingKey]: {
            ...pendingEntry,
            createdAtMs: Date.now(),
          },
        },
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    );

  const promptText = sessionExpiredNote
    ? `⏳ انتهت جلسة المورد السابق تلقائياً بعد ساعتين خمول.\n🏪 <b>${itemLabelAr} ده تبع أنهي مورد؟</b> اختر المورد الآن:`
    : `🏪 <b>${itemLabelAr} ده تبع أنهي مورد؟</b>\nاختر المورد الآن وسيتم التحليل فوراً وتثبيته للدفعة الحالية:`;

  await sendTelegramMessageTracked(
    db,
    chatId,
    promptText,
    buildSuppliersKeyboard(activeSuppliers, `od_adm_p:${pendingKey}`),
    true
  ).catch(() => {});

  return { supplier: null, autoDetected: false };
}

async function handleTelegramCatalogPhoto(db, message, config) {
  const chatId = (message.chat?.id ?? "").toString().trim();
  if (!chatId) return;

  const adminChatId = (config.telegramAdminChatId || "").toString().trim();
  const isSentByAdmin = adminChatId !== "" && chatId === adminChatId;
  const payload = extractPhotoPayloadFromMessage(message);
  if (!payload.fileId) return;

  const activeSuppliers = await getActiveSuppliersList(db);

  if (isSentByAdmin) {
    const { supplier, autoDetected } = await resolveSupplierOrPromptAdmin({
      db,
      message,
      activeSuppliers,
      chatId,
      pendingEntry: {
        kind: "photo",
        fileId: payload.fileId,
        fileUniqueId: payload.fileUniqueId,
        fileSize: payload.fileSize,
        isDocument: payload.isDocument,
        rawCaption: payload.rawCaption,
      },
      itemLabelAr: "الصورة",
    });
    if (!supplier) return;

    await processTelegramPhotoForSupplier({
      db,
      supplier,
      fileId: payload.fileId,
      fileUniqueId: payload.fileUniqueId,
      fileSize: payload.fileSize,
      isDocument: payload.isDocument,
      rawCaption: payload.rawCaption,
      replyChatId: chatId,
      adminChatId,
      isSentByAdmin: true,
      autoDetectedSource: autoDetected,
    });
    return;
  }

  const matchedSupplier = activeSuppliers.find(
    (s) => (s.telegramChatId || "").toString().trim() === chatId
  );
  if (!matchedSupplier) {
    await sendTelegramMessage(
      chatId,
      "⚠️ هذا الحساب غير مربوط في <b>RAMY STORE</b>.\nأرسل <code>/id</code> للحصول على رقم الربط وأدخله في التطبيق."
    ).catch(() => {});
    return;
  }

  await processTelegramPhotoForSupplier({
    db,
    supplier: matchedSupplier,
    fileId: payload.fileId,
    fileUniqueId: payload.fileUniqueId,
    fileSize: payload.fileSize,
    isDocument: payload.isDocument,
    rawCaption: payload.rawCaption,
    replyChatId: chatId,
    adminChatId,
    isSentByAdmin: false,
    autoDetectedSource: true,
  });
}

async function handleTelegramCatalogPdf(db, message, config) {
  const chatId = (message.chat?.id ?? "").toString().trim();
  if (!chatId) return;

  const payload = extractPdfPayloadFromMessage(message);
  if (!payload) return;

  const adminChatId = (config.telegramAdminChatId || "").toString().trim();
  const isSentByAdmin = adminChatId !== "" && chatId === adminChatId;
  const activeSuppliers = await getActiveSuppliersList(db);

  if (isSentByAdmin) {
    const { supplier, autoDetected } = await resolveSupplierOrPromptAdmin({
      db,
      message,
      activeSuppliers,
      chatId,
      pendingEntry: {
        kind: "pdf",
        fileId: payload.fileId,
        fileUniqueId: payload.fileUniqueId,
        fileSize: payload.fileSize,
        fileName: payload.fileName,
        rawCaption: payload.rawCaption,
      },
      itemLabelAr: `ملف الـ PDF (${escapeHtml(payload.fileName)})`,
    });
    if (!supplier) return;

    await processTelegramPdfForSupplier({
      db,
      supplier,
      fileId: payload.fileId,
      fileUniqueId: payload.fileUniqueId,
      fileSize: payload.fileSize,
      fileName: payload.fileName,
      rawCaption: payload.rawCaption,
      replyChatId: chatId,
      adminChatId,
      isSentByAdmin: true,
      autoDetectedSource: autoDetected,
    });
    return;
  }

  const matchedSupplier = activeSuppliers.find(
    (s) => (s.telegramChatId || "").toString().trim() === chatId
  );
  if (!matchedSupplier) {
    await sendTelegramMessage(
      chatId,
      "⚠️ هذا الحساب غير مربوط في <b>RAMY STORE</b>.\nأرسل <code>/id</code> للحصول على رقم الربط وأدخله في التطبيق."
    ).catch(() => {});
    return;
  }

  await processTelegramPdfForSupplier({
    db,
    supplier: matchedSupplier,
    fileId: payload.fileId,
    fileUniqueId: payload.fileUniqueId,
    fileSize: payload.fileSize,
    fileName: payload.fileName,
    rawCaption: payload.rawCaption,
    replyChatId: chatId,
    adminChatId,
    isSentByAdmin: false,
    autoDetectedSource: true,
  });
}

async function handleTelegramCatalogText(db, message, config) {
  const chatId = (message.chat?.id ?? "").toString().trim();
  const rawText = (message.text || "").toString().trim();
  if (!chatId || !looksLikePriceListText(rawText)) return;

  const adminChatId = (config.telegramAdminChatId || "").toString().trim();
  const isSentByAdmin = adminChatId !== "" && chatId === adminChatId;
  const activeSuppliers = await getActiveSuppliersList(db);

  if (isSentByAdmin) {
    const { supplier, autoDetected } = await resolveSupplierOrPromptAdmin({
      db,
      message,
      activeSuppliers,
      chatId,
      pendingEntry: {
        kind: "text",
        rawText: rawText.slice(0, 12000),
      },
      itemLabelAr: "قائمة الأسعار النصية",
    });
    if (!supplier) return;

    await processTelegramTextCatalogForSupplier({
      db,
      supplier,
      rawText,
      replyChatId: chatId,
      adminChatId,
      isSentByAdmin: true,
      autoDetectedSource: autoDetected,
    });
    return;
  }

  const matchedSupplier = activeSuppliers.find(
    (s) => (s.telegramChatId || "").toString().trim() === chatId
  );
  if (!matchedSupplier) return;

  await processTelegramTextCatalogForSupplier({
    db,
    supplier: matchedSupplier,
    rawText,
    replyChatId: chatId,
    adminChatId,
    isSentByAdmin: false,
    autoDetectedSource: true,
  });
}

async function handleAdminStagingCallback({
  db,
  action,
  stagingId,
  config,
  overrideSellingPrice = 0,
}) {
  const stagingRef = db.collection(ON_DEMAND_COLLECTIONS.staging).doc(stagingId);
  const snap = await stagingRef.get();
  if (!snap.exists) {
    return { message: "العنصر غير موجود في صندوق المراجعة", clearButtons: true, ok: false, item: null };
  }

  const item = snap.data() || {};
  if (item.status !== "pending") {
    return { message: "ℹ️ تم التعامل مع هذا العنصر مسبقاً", clearButtons: true, ok: false, item };
  }
  const nowTs = admin.firestore.Timestamp.now();

  if (action === "od_stg_no") {
    const sourceUrl = (item.sourceImageUrl || "").toString().trim();
    if (sourceUrl.includes("on_demand_staging")) {
      try {
        const match = /\/o\/([^?]+)/.exec(sourceUrl);
        if (match && match[1]) await admin.storage().bucket().file(decodeURIComponent(match[1])).delete();
      } catch (_) {}
    }
    await stagingRef.update({
      status: "rejected",
      notes: "تم الرفض والحذف من بوت تيليجرام",
      updatedAt: nowTs,
    });
    return { message: "🗑️ تم رفض وحذف المنتج", clearButtons: true, deleteCard: true, ok: true, item };
  }

  const wholesale = Number(item.extractedWholesalePrice || 0);
  if (wholesale <= 0) {
    return {
      message: "⚠️ سعر الجملة غير محدد — استخدم «تعديل الجملة» أولاً",
      clearButtons: false,
      ok: false,
      item,
    };
  }

  const supSnap = item.supplierId
    ? await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(item.supplierId).get()
    : null;
  const supplier = supSnap && supSnap.exists ? supSnap.data() || {} : {};
  const hasManualCompPrice = Number(overrideSellingPrice) > wholesale;

  const isMergeMode =
    action === "od_stg_mrg" ||
    (action === "od_stg_cmp" && Boolean((item.matchedExistingProductId || "").toString().trim()));

  if (!isMergeMode) {
    const selectedName = (item.selectedName || "").toString().trim();
    if (!selectedName) {
      return { message: "⚠️ اسم المنتج فارغ — راجعه من التطبيق", clearButtons: false, ok: false, item };
    }

    const apiKey = (process.env.GEMINI_API_KEY || "").trim();
    let description = (item.aiGeneratedDescription || "").toString().trim();
    if (!description && apiKey) description = await generateQuickDescriptionAr(selectedName, apiKey);

    const autoSelling = odCalculateSelling(
      wholesale,
      config,
      supplier.customProfitPercent ?? null,
      supplier.customMinProfitFloorEgp ?? null
    );
    const finalSelling = hasManualCompPrice ? odRoundMoney(overrideSellingPrice) : autoSelling;

    const images =
      Array.isArray(item.cleanImages) && item.cleanImages.length > 0
        ? [...item.cleanImages]
        : item.sourceImageUrl
        ? [item.sourceImageUrl]
        : [];

    const prodRef = db.collection(ON_DEMAND_COLLECTIONS.products).doc();
    const offer = {
      supplierId: item.supplierId || "",
      supplierName: supplier.name || item.supplierName || "",
      wholesalePrice: odRoundMoney(wholesale),
      previousWholesalePrice: 0,
      supplierReliabilityScore: Number(supplier.reliabilityScore ?? 85),
      isAvailable: true,
      isSupplierActive: supplier.isActive !== false,
      lastSyncedAt: nowTs,
      isConsignment: false,
      consignmentQty: 0,
      consignmentReceivedAt: null,
      consignmentReceiptPhotoUrl: "",
    };

    const batch = db.batch();
    batch.set(prodRef, {
      id: prodRef.id,
      name: selectedName,
      nameAr: (item.selectedNameAr || selectedName).toString().trim(),
      nameEn: (item.selectedNameEn || selectedName).toString().trim(),
      description,
      descriptionAr: description,
      descriptionEn: "",
      brand: (item.brand || "").toString().trim(),
      modelNumber: (item.modelNumber || "").toString().trim(),
      normalizedMatchKey: item.normalizedMatchKey || odNormalizeKey(item.brand, item.modelNumber),
      category: item.suggestedCategory || "Uncategorized",
      subCategory: item.suggestedSubCategory || "Uncategorized",
      imageUrl: images[0] || "",
      images,
      variations: [],
      barcodes: [],
      supplierOffers: [offer],
      manualPriceOverride: hasManualCompPrice ? finalSelling : null,
      cachedBestSellingPrice: finalSelling,
      cachedBestWholesalePrice: odRoundMoney(wholesale),
      cachedBestSupplierId: offer.supplierId,
      cachedBestSupplierName: offer.supplierName,
      isFrozen: false,
      isActive: true,
      isArchived: false,
      totalSoldUnits: 0,
      totalReturnedUnits: 0,
      uniqueBuyerIds: [],
      totalNetProfitGenerated: 0,
      lastSyncedAt: nowTs,
      createdAt: nowTs,
      updatedAt: nowTs,
    });
    batch.update(stagingRef, {
      status: "approved",
      aiGeneratedDescription: description,
      calculatedSellingPrice: finalSelling,
      matchedExistingProductId: prodRef.id,
      updatedAt: nowTs,
    });
    await batch.commit();

    return {
      message: `✅ تم اعتماد ونشر «${selectedName}» (${finalSelling} ج.م)`,
      cardStamp: `✅ <b>تم الاعتماد والنشر بالكتالوج (${finalSelling} ج.م)</b>`,
      clearButtons: true,
      ok: true,
      item,
    };
  }

  const targetProductId = (item.matchedExistingProductId || "").toString().trim();
  if (!targetProductId) {
    return {
      message: "⚠️ المنتج المطابق غير محدد — راجعه من التطبيق",
      clearButtons: false,
      ok: false,
      item,
    };
  }

  const prodRef = db.collection(ON_DEMAND_COLLECTIONS.products).doc(targetProductId);
  const txRes = await db.runTransaction(async (tx) => {
    const pSnap = await tx.get(prodRef);
    if (!pSnap.exists) return { ok: false, message: "المنتج الأصلي غير موجود" };
    const pd = pSnap.data() || {};
    const offers = Array.isArray(pd.supplierOffers) ? [...pd.supplierOffers] : [];
    const idx = offers.findIndex((o) => o.supplierId === item.supplierId);
    const prevPrice = idx >= 0 ? Number(offers[idx].wholesalePrice || 0) : 0;

    const nextOffer = {
      ...(idx >= 0 ? offers[idx] : {}),
      supplierId: item.supplierId || "",
      supplierName: supplier.name || item.supplierName || "",
      wholesalePrice: odRoundMoney(wholesale),
      previousWholesalePrice: prevPrice > 0 ? prevPrice : odRoundMoney(wholesale),
      supplierReliabilityScore: Number(supplier.reliabilityScore ?? 85),
      isAvailable: true,
      isSupplierActive: supplier.isActive !== false,
      lastSyncedAt: nowTs,
    };
    if (idx >= 0) offers[idx] = nextOffer;
    else offers.push(nextOffer);

    const bestOffer = pickBestOffer(offers) || nextOffer;
    const bestWholesale = Number(bestOffer.wholesalePrice || wholesale);
    const bestIsCurrent = bestOffer.supplierId === item.supplierId;
    const bestSell = odCalculateSelling(
      bestWholesale,
      config,
      bestIsCurrent ? supplier.customProfitPercent ?? null : null,
      bestIsCurrent ? supplier.customMinProfitFloorEgp ?? null : null
    );
    const effectiveSell = hasManualCompPrice
      ? odRoundMoney(overrideSellingPrice)
      : pd.manualPriceOverride && Number(pd.manualPriceOverride) > 0
      ? Number(pd.manualPriceOverride)
      : bestSell;

    tx.update(prodRef, {
      supplierOffers: offers,
      cachedBestWholesalePrice: odRoundMoney(bestWholesale),
      manualPriceOverride: hasManualCompPrice ? effectiveSell : pd.manualPriceOverride ?? null,
      cachedBestSellingPrice: effectiveSell,
      cachedBestSupplierId: bestOffer.supplierId || item.supplierId || "",
      cachedBestSupplierName: bestOffer.supplierName || supplier.name || "",
      isFrozen: false,
      lastSyncedAt: nowTs,
      updatedAt: nowTs,
    });
    tx.update(stagingRef, {
      status: "merged",
      calculatedSellingPrice: effectiveSell,
      updatedAt: nowTs,
    });
    return {
      ok: true,
      effectiveSell,
      message: `🔄 تم الدمج/التحديث في «${pd.name || item.selectedName}» (${effectiveSell} ج.م)`,
    };
  });

  return {
    message: txRes.message,
    cardStamp: txRes.ok ? `🔄 <b>تم الدمج والتحديث بالكتالوج (${txRes.effectiveSell} ج.م)</b>` : "",
    clearButtons: txRes.ok,
    ok: txRes.ok,
    item,
  };
}

async function handleAdminMarketPriceCallback({
  db,
  chatId,
  messageId,
  isPhoto,
  stagingId,
}) {
  const stagingRef = db.collection(ON_DEMAND_COLLECTIONS.staging).doc(stagingId);
  const snap = await stagingRef.get();
  if (!snap.exists) return;

  const item = snap.data() || {};
  const serperKey = (process.env.SERPER_API_KEY || "").trim();
  const geminiKey = (process.env.GEMINI_API_KEY || "").trim();

  try {
    const mkt = await fetchEgyptMarketPrices({
      productName: item.selectedName || "",
      brand: item.brand || "",
      modelNumber: item.modelNumber || "",
      wholesalePrice: Number(item.extractedWholesalePrice || 0),
      sellingPrice: Number(item.calculatedSellingPrice || 0),
      serperKey,
      geminiKey,
    });

    await stagingRef
      .update({
        marketPriceSnapshot: mkt,
        updatedAt: admin.firestore.Timestamp.now(),
      })
      .catch(() => {});

    const updatedCaption = buildStagingCardCaption(item, mkt);
    const updatedKb = buildStagingCardKeyboard(item, stagingId, mkt);
    const edited = await editTelegramCardMessage(chatId, messageId, isPhoto, updatedCaption, updatedKb);

    if (!edited) {
      await sendTelegramMessageTracked(db, chatId, updatedCaption, updatedKb, true).catch(() => {});
    }
  } catch (err) {
    console.error("Telegram Market Price Error:", err.message);
    const fallbackCaption = buildStagingCardCaption(item, { foundCount: 0 });
    const fallbackKb = buildStagingCardKeyboard(item, stagingId, { foundCount: 0 });
    await editTelegramCardMessage(chatId, messageId, isPhoto, fallbackCaption, fallbackKb).catch(() => {});
  }
}

async function handleAdminPriceEditInput({ db, chatId, rawText, session, config }) {
  const editCtx = session.awaitingPriceEdit;
  if (!editCtx || !editCtx.stagingId) return false;

  if (Date.now() - Number(editCtx.createdAtMs || 0) > 15 * 60 * 1000) {
    await db
      .collection(ON_DEMAND_COLLECTIONS.settings)
      .doc(TG_ADMIN_SESSION_DOC)
      .update({ awaitingPriceEdit: admin.firestore.FieldValue.delete() })
      .catch(() => {});
    return false;
  }

  const newWholesale = parseCleanPrice(rawText);

  if (!Number.isFinite(newWholesale) || newWholesale <= 0) {
    await sendTelegramMessageTracked(
      db,
      chatId,
      "⚠️ برجاء إرسال رقم صحيح لسعر الجملة (مثال: <code>450</code>) أو اضغط إلغاء.",
      { inline_keyboard: [[{ text: "❌ إلغاء التعديل", callback_data: "od_adm_canep" }]] },
      true
    ).catch(() => {});
    return true;
  }

  const stagingRef = db.collection(ON_DEMAND_COLLECTIONS.staging).doc(editCtx.stagingId);
  const snap = await stagingRef.get();

  await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(TG_ADMIN_SESSION_DOC)
    .update({ awaitingPriceEdit: admin.firestore.FieldValue.delete() })
    .catch(() => {});

  if (editCtx.promptMessageId) {
    await deleteTelegramMessageSafe(chatId, editCtx.promptMessageId);
  }

  if (!snap.exists) {
    await sendTelegramMessageTracked(db, chatId, "⚠️ العنصر غير موجود حالياً.", ADMIN_REPLY_KEYBOARD, true).catch(() => {});
    return true;
  }

  const item = snap.data() || {};
  const supSnap = item.supplierId
    ? await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(item.supplierId).get()
    : null;
  const supplier = supSnap && supSnap.exists ? supSnap.data() || {} : {};
  const newSelling = odCalculateSelling(
    newWholesale,
    config,
    supplier.customProfitPercent ?? null,
    supplier.customMinProfitFloorEgp ?? null
  );

  await stagingRef.update({
    extractedWholesalePrice: newWholesale,
    calculatedSellingPrice: newSelling,
    updatedAt: admin.firestore.Timestamp.now(),
  });

  const updatedItem = {
    ...item,
    extractedWholesalePrice: newWholesale,
    calculatedSellingPrice: newSelling,
  };
  const updatedCaption = buildStagingCardCaption(updatedItem, item.marketPriceSnapshot || null);
  const updatedKb = buildStagingCardKeyboard(updatedItem, editCtx.stagingId, item.marketPriceSnapshot || null);

  if (editCtx.cardMessageId) {
    await editTelegramCardMessage(
      chatId,
      editCtx.cardMessageId,
      editCtx.cardIsPhoto === true,
      updatedCaption,
      updatedKb
    );
  }

  await sendTelegramMessageTracked(
    db,
    chatId,
    `✅ تم تحديث سعر الجملة لـ <b>${escapeHtml(item.selectedName || "")}</b>:\n• الجملة: <b>${newWholesale} ج.م</b> | البيع الجديد: <b>${newSelling} ج.م</b>`,
    ADMIN_REPLY_KEYBOARD,
    true
  ).catch(() => {});

  return true;
}

async function handleAdminCleanChat(db, chatId) {
  const session = await getAdminBotSession(db);
  const tracked = Array.isArray(session.trackedBotMessages) ? session.trackedBotMessages : [];
  const cutoffMs = Date.now() - 47 * 60 * 60 * 1000;

  const uniqueIds = [];
  const seen = new Set();
  for (const entry of tracked) {
    const id = Number(entry?.id || 0);
    const ts = Number(entry?.ts || 0);
    if (id > 0 && ts >= cutoffMs && !seen.has(id)) {
      seen.add(id);
      uniqueIds.push(id);
    }
  }

  let deletedCount = 0;
  for (let i = 0; i < uniqueIds.length; i += 10) {
    const chunk = uniqueIds.slice(i, i + 10);
    const results = await Promise.allSettled(
      chunk.map((mid) => deleteTelegramMessageSafe(chatId, mid))
    );
    for (const r of results) {
      if (r.status === "fulfilled" && r.value === true) deletedCount++;
    }
  }

  await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(TG_ADMIN_SESSION_DOC)
    .set(
      {
        trackedBotMessages: [],
        batchCounter: 0,
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    )
    .catch(() => {});

  await sendTelegramMessageTracked(
    db,
    chatId,
    `🧹 <b>تم تنظيف رسائل البوت بنجاح</b> (تم مسح <b>${deletedCount}</b> رسالة من آخر 48 ساعة).\n` +
      `💡 <i>لإخلاء رسائلك القديمة أو ما مر عليه أكثر من 48 ساعة: اضغط ⋮ بالأعلى ← مسح السجل (Clear History) ولن يؤثر ذلك على أي بيانات في التطبيق.</i>`,
    ADMIN_REPLY_KEYBOARD,
    true
  ).catch(() => {});
}

async function handleAdminPendingSummary(db, chatId, session) {
  const setAtMs = Number(session.activeSupplierSetAtMs || 0);
  const isFresh = setAtMs > 0 && Date.now() - setAtMs <= TG_ADMIN_SESSION_IDLE_MS;
  const activeId = isFresh ? (session.activeSupplierId || "").toString().trim() : "";
  const activeName = isFresh ? (session.activeSupplierName || "").toString().trim() : "";

  const snap = await db
    .collection(ON_DEMAND_COLLECTIONS.staging)
    .where("status", "==", "pending")
    .get();
  const docs = (activeId
    ? snap.docs.filter((d) => (d.data()?.supplierId || "") === activeId)
    : snap.docs
  ).sort((a, b) => {
    const ta = a.data()?.createdAt?.toMillis?.() || 0;
    const tb = b.data()?.createdAt?.toMillis?.() || 0;
    return tb - ta;
  });

  let readyCount = 0;
  let missingPriceCount = 0;
  let quarantineCount = 0;
  let aiFailedCount = 0;
  const itemLines = [];

  for (let i = 0; i < docs.length; i++) {
    const it = docs[i].data() || {};
    const name = (it.selectedName || "بدون اسم").toString().trim().slice(0, 42);
    const price = odRoundMoney(it.extractedWholesalePrice || 0);

    let icon = "✅";
    if (Number(it.aiConfidenceScore ?? 0) <= 0) {
      aiFailedCount++;
      icon = "❌";
    } else if (it.type === "quarantinePriceAnomaly") {
      quarantineCount++;
      icon = "🛑";
    } else if (price <= 0 || !name) {
      missingPriceCount++;
      icon = "⚠️";
    } else {
      readyCount++;
    }

    if (i < 20) {
      itemLines.push(
        `${i + 1}. ${icon} ${escapeHtml(name)} — <b>${price > 0 ? `${price} ج` : "بدون سعر"}</b>`
      );
    }
  }

  const header = activeName
    ? `📊 <b>ملخص المعلّق للمورد: ${escapeHtml(activeName)}</b>`
    : `📊 <b>ملخص كل العناصر المعلّقة بالصندوق</b>`;

  const listBlock =
    itemLines.length > 0
      ? `\n-----------------\n${itemLines.join("\n")}${
          docs.length > 20 ? `\n<i>... و ${docs.length - 20} منتج آخر في صندوق المراجعة بالتطبيق</i>` : ""
        }`
      : "";

  const msg =
    `${header}\n-----------------\n` +
    `• إجمالي المعلّق في التطبيق: <b>${docs.length}</b> منتج\n` +
    `• ✅ جاهز للاعتماد الجماعي: <b>${readyCount}</b>\n` +
    `${missingPriceCount > 0 ? `• ⚠️ بدون سعر جملة: <b>${missingPriceCount}</b>\n` : ""}` +
    `${quarantineCount > 0 ? `• 🛑 حجر صحي فرق سعر: <b>${quarantineCount}</b>\n` : ""}` +
    `${aiFailedCount > 0 ? `• ❌ فشل تحليل AI: <b>${aiFailedCount}</b>\n` : ""}` +
    `${listBlock}`;

  await sendTelegramMessageTracked(db, chatId, msg, ADMIN_REPLY_KEYBOARD, true).catch(() => {});
}

// =======================================================
// مساعدات التوازي وحماية تكرار update_id في بوت التليجرام
// =======================================================
async function runInChunks(items, chunkSize, worker) {
  for (let i = 0; i < items.length; i += chunkSize) {
    const chunk = items.slice(i, i + chunkSize);
    await Promise.allSettled(chunk.map((item) => worker(item)));
  }
}

async function claimTelegramUpdateId(db, updateId) {
  const numId = Number(updateId);
  if (!Number.isFinite(numId) || numId <= 0) return true;
  const ref = db.collection(ON_DEMAND_COLLECTIONS.settings).doc(TG_ADMIN_SESSION_DOC);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const existing = Array.isArray(snap.data()?.processedUpdateIds)
      ? snap.data().processedUpdateIds
      : [];
    if (existing.includes(numId)) return false;
    const nextList = [...existing.slice(-79), numId];
    tx.set(
      ref,
      {
        processedUpdateIds: nextList,
        updatedAt: admin.firestore.Timestamp.now(),
      },
      { merge: true }
    );
    return true;
  });
}

async function handleAdminBatchApproveAll(db, chatId, session, config) {
  const activeId = (session.activeSupplierId || "").toString().trim();
  const activeName = (session.activeSupplierName || "").toString().trim();
  if (!activeId) {
    await sendTelegramMessageTracked(
      db,
      chatId,
      "⚠️ برجاء اختيار <b>المورد النشط</b> أولاً من الزر بالأسفل قبل تنفيذ الاعتماد الجماعي.",
      ADMIN_REPLY_KEYBOARD,
      true
    ).catch(() => {});
    return;
  }

  const snap = await db
    .collection(ON_DEMAND_COLLECTIONS.staging)
    .where("status", "==", "pending")
    .get();
  const supplierDocs = snap.docs.filter((d) => (d.data()?.supplierId || "") === activeId);
  if (supplierDocs.length === 0) {
    await setAdminActiveSupplier(db, null).catch(() => {});
    await sendTelegramMessageTracked(
      db,
      chatId,
      `ℹ️ لا توجد منتجات معلّقة حالياً للمورد <b>${escapeHtml(activeName)}</b>.\n🔓 تم إلغاء تثبيت المورد النشط تلقائياً.`,
      ADMIN_REPLY_KEYBOARD,
      true
    ).catch(() => {});
    return;
  }

  await sendTelegramMessageTracked(
    db,
    chatId,
    `⏳ جاري اعتماد ونشر المنتجات الجاهزة للمورد <b>${escapeHtml(activeName)}</b> (${supplierDocs.length} عنصر)...`,
    null,
    true
  ).catch(() => {});

  let approvedNew = 0;
  let mergedExisting = 0;
  let skippedMissingPrice = 0;
  let skippedQuarantine = 0;
  let skippedFailed = 0;

  await runInChunks(supplierDocs, 4, async (doc) => {
    const it = doc.data() || {};
    if (Number(it.aiConfidenceScore ?? 0) <= 0) {
      skippedFailed++;
      return;
    }
    if (it.type === "quarantinePriceAnomaly") {
      skippedQuarantine++;
      return;
    }
    if (
      Number(it.extractedWholesalePrice ?? 0) <= 0 ||
      !(it.selectedName || "").toString().trim()
    ) {
      skippedMissingPrice++;
      return;
    }

    const action = it.matchedExistingProductId ? "od_stg_mrg" : "od_stg_ok";
    try {
      const res = await handleAdminStagingCallback({ db, action, stagingId: doc.id, config });
      if (res.ok) {
        if (action === "od_stg_mrg") mergedExisting++;
        else approvedNew++;
        if (it.telegramCardMessageId) {
          await clearTelegramInlineKeyboard(chatId, it.telegramCardMessageId);
        }
      } else {
        skippedFailed++;
      }
    } catch (_) {
      skippedFailed++;
    }
  });

  await setAdminActiveSupplier(db, null).catch(() => {});

  const totalLeft = skippedMissingPrice + skippedQuarantine + skippedFailed;
  const report =
    `✅ <b>تقرير الاعتماد الجماعي — ${escapeHtml(activeName)}</b>\n-----------------\n` +
    `• تم نشر منتجات جديدة: <b>${approvedNew}</b>\n` +
    `• تم دمج/تحديث منتجات قائمة: <b>${mergedExisting}</b>\n` +
    `${totalLeft > 0 ? `-----------------\n⚠️ تبقّى <b>${totalLeft}</b> عنصر للمراجعة في التطبيق:\n` : ""}` +
    `${skippedMissingPrice > 0 ? `  - بدون سعر جملة: <b>${skippedMissingPrice}</b>\n` : ""}` +
    `${skippedQuarantine > 0 ? `  - حجر صحي (فرق سعر): <b>${skippedQuarantine}</b>\n` : ""}` +
    `${skippedFailed > 0 ? `  - فشل تحليل/حفظ: <b>${skippedFailed}</b>\n` : ""}` +
    `-----------------\n🔓 <i>تم إلغاء تثبيت المورد النشط تلقائياً لحماية الدفعة القادمة.</i>`;
  await sendTelegramMessageTracked(db, chatId, report, ADMIN_REPLY_KEYBOARD, true).catch(() => {});
}

async function handleAdminBatchApproveByBatchId(db, chatId, batchId, config) {
  if (!batchId) return;
  const snap = await db
    .collection(ON_DEMAND_COLLECTIONS.staging)
    .where("batchId", "==", batchId)
    .get();
  const pendingDocs = snap.docs.filter((d) => (d.data()?.status || "") === "pending");

  if (pendingDocs.length === 0) {
    await sendTelegramMessageTracked(
      db,
      chatId,
      "ℹ️ تم التعامل مع جميع أصناف هذه الدفعة مسبقاً.",
      ADMIN_REPLY_KEYBOARD,
      true
    ).catch(() => {});
    return;
  }

  const supplierId = (pendingDocs[0].data()?.supplierId || "").toString();
  const supplierName = (pendingDocs[0].data()?.supplierName || "").toString();

  await sendTelegramMessageTracked(
    db,
    chatId,
    `⏳ جاري اعتماد ونشر الدفعة (${pendingDocs.length} صنف) للمورد <b>${escapeHtml(supplierName)}</b>...`,
    null,
    true
  ).catch(() => {});

  let approvedNew = 0;
  let mergedExisting = 0;
  let skippedCount = 0;

  await runInChunks(pendingDocs, 4, async (doc) => {
    const it = doc.data() || {};
    if (
      Number(it.aiConfidenceScore ?? 0) <= 0 ||
      it.type === "quarantinePriceAnomaly" ||
      Number(it.extractedWholesalePrice ?? 0) <= 0 ||
      !(it.selectedName || "").toString().trim()
    ) {
      skippedCount++;
      return;
    }

    const action = it.matchedExistingProductId ? "od_stg_mrg" : "od_stg_ok";
    try {
      const res = await handleAdminStagingCallback({ db, action, stagingId: doc.id, config });
      if (res.ok) {
        if (action === "od_stg_mrg") mergedExisting++;
        else approvedNew++;
      } else {
        skippedCount++;
      }
    } catch (_) {
      skippedCount++;
    }
  });

  let unpinnedNote = "";
  if (supplierId) {
    const remainingSnap = await db
      .collection(ON_DEMAND_COLLECTIONS.staging)
      .where("status", "==", "pending")
      .get();
    const stillHasPending = remainingSnap.docs.some((d) => d.data()?.supplierId === supplierId);
    if (!stillHasPending) {
      await setAdminActiveSupplier(db, null).catch(() => {});
      unpinnedNote = `\n🔓 <i>تم إلغاء تثبيت المورد النشط تلقائياً لعدم وجود عناصر معلّقة أخرى له.</i>`;
    }
  }

  await sendTelegramMessageTracked(
    db,
    chatId,
    `✅ <b>تم اعتماد الدفعة — ${escapeHtml(supplierName)}</b>\n` +
      `• نشر جديد: <b>${approvedNew}</b> | دمج/تحديث: <b>${mergedExisting}</b>` +
      `${skippedCount > 0 ? `\n• تبقّى للمراجعة في التطبيق (حجر/بدون سعر): <b>${skippedCount}</b>` : ""}` +
      unpinnedNote,
    ADMIN_REPLY_KEYBOARD,
    true
  ).catch(() => {});
}

async function handleAdminBatchRejectByBatchId(db, chatId, batchId) {
  if (!batchId) return;
  const snap = await db
    .collection(ON_DEMAND_COLLECTIONS.staging)
    .where("batchId", "==", batchId)
    .get();
  const pendingDocs = snap.docs.filter((d) => (d.data()?.status || "") === "pending");

  if (pendingDocs.length === 0) {
    await sendTelegramMessageTracked(
      db,
      chatId,
      "ℹ️ لا توجد عناصر معلّقة في هذه الدفعة.",
      ADMIN_REPLY_KEYBOARD,
      true
    ).catch(() => {});
    return;
  }

  const nowTs = admin.firestore.Timestamp.now();
  for (let i = 0; i < pendingDocs.length; i += 400) {
    const chunk = pendingDocs.slice(i, i + 400);
    const batch = db.batch();
    for (const doc of chunk) {
      batch.update(doc.ref, {
        status: "rejected",
        notes: "تم رفض الدفعة بالكامل من بوت تيليجرام",
        updatedAt: nowTs,
      });
    }
    await batch.commit();
  }

  await sendTelegramMessageTracked(
    db,
    chatId,
    `🗑️ تم رفض وحذف <b>${pendingDocs.length}</b> صنف من هذه الدفعة بنجاح.`,
    ADMIN_REPLY_KEYBOARD,
    true
  ).catch(() => {});
}


// ================= [نهاية الجزء 2 من 3 — الصق الجزء 3 أسفل هذا السطر مباشرة] =================
// =======================================================
// 11. [On-Demand] Webhook تفاعلي مؤمّن بالكامل لبوت التليجرام الشامل
// =======================================================
exports.onDemandTelegramWebhook = onRequest(
  {
    secrets: ["TELEGRAM_BOT_TOKEN", "TELEGRAM_WEBHOOK_SECRET", "GEMINI_API_KEY", "SERPER_API_KEY"],
    timeoutSeconds: 240,
  },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).send("Method Not Allowed");
      return;
    }

    const expectedSecret = (process.env.TELEGRAM_WEBHOOK_SECRET || "").trim();
    const incomingSecret = (req.get("x-telegram-bot-api-secret-token") || "").trim();
    if (!expectedSecret || !timingSafeEquals(incomingSecret, expectedSecret)) {
      console.warn("Telegram Webhook: rejected unauthorized request");
      res.status(403).send("Forbidden");
      return;
    }

    try {
      const token = getTelegramToken();
      const update = req.body || {};
      const db = admin.firestore();

      if (update.update_id !== undefined && update.update_id !== null) {
        const claimed = await claimTelegramUpdateId(db, update.update_id).catch(() => true);
        if (!claimed) {
          res.status(200).send("OK");
          return;
        }
      }

      const config = await getOnDemandMainConfig(db);
      const adminChatId = (config.telegramAdminChatId || "").toString().trim();

      if (update.message && update.message.chat && update.message.chat.id) {
        const msg = update.message;
        const chatId = msg.chat.id.toString();
        const text = (msg.text || "").toString().trim();
        const isAdmin = adminChatId !== "" && chatId === adminChatId;

        if (text.startsWith("/id")) {
          await sendTelegramMessageTracked(
            db,
            chatId,
            `🆔 رقم الـ Chat ID الخاص بك هو:\n<code>${escapeHtml(chatId)}</code>`,
            null,
            isAdmin
          ).catch(() => {});
          res.status(200).send("OK");
          return;
        }

        if (text.startsWith("/start")) {
          if (isAdmin) {
            const session = await getAdminBotSession(db);
            const setAtMs = Number(session.activeSupplierSetAtMs || 0);
            const isFresh = setAtMs > 0 && Date.now() - setAtMs <= TG_ADMIN_SESSION_IDLE_MS;
            const activeSupName = isFresh ? (session.activeSupplierName || "").toString().trim() : "";
            await sendTelegramMessageTracked(
              db,
              chatId,
              `👋 أهلاً بك يا باشمهندس في بوت تشغيل <b>RAMY STORE الشامل</b>\n` +
                `🏪 المورد النشط حالياً: <b>${escapeHtml(activeSupName || "غير محدد")}</b>\n\n` +
                `• ابعت أو اعمل Forward لـ: <b>صور الكتالوج</b>، أو <b>ملف PDF</b>، أو <b>قائمة أسعار نصية منسوخة</b> من واتساب/ماسنجر.\n` +
                `• يتم فك تثبيت المورد تلقائياً بعد «اعتماد الكل» أو بعد ساعتين خمول لمنع اختلاط الكتالوجات.`,
              ADMIN_REPLY_KEYBOARD,
              true
            ).catch(() => {});
          } else {
            await sendTelegramMessage(
              chatId,
              `👋 أهلاً بك في بوت تشغيل <b>RAMY STORE</b>\nرقم الـ Chat ID الخاص بك هو:\n<code>${escapeHtml(chatId)}</code>\nانسخ الرقم وأرسله لإدارة المتجر لربط حسابك.`
            ).catch(() => {});
          }
          res.status(200).send("OK");
          return;
        }

        if (isAdmin && (text === TG_BTN_CHANGE_SUPPLIER || text.startsWith("/supplier") || text.startsWith("/s"))) {
          const suppliers = await getActiveSuppliersList(db);
          if (suppliers.length === 0) {
            await sendTelegramMessageTracked(
              db,
              chatId,
              "⚠️ لا يوجد موردون نشطون حالياً.",
              ADMIN_REPLY_KEYBOARD,
              true
            ).catch(() => {});
          } else {
            const session = await getAdminBotSession(db);
            const setAtMs = Number(session.activeSupplierSetAtMs || 0);
            const isFresh = setAtMs > 0 && Date.now() - setAtMs <= TG_ADMIN_SESSION_IDLE_MS;
            const cur = isFresh ? (session.activeSupplierName || "").toString().trim() : "";
            const kb = buildSuppliersKeyboard(suppliers, "od_adm_sup");
            kb.inline_keyboard.push([{ text: "❌ إلغاء تثبيت المورد", callback_data: "od_adm_clear" }]);
            await sendTelegramMessageTracked(
              db,
              chatId,
              `🏪 <b>اختر المورد النشط للدفعة القادمة:</b>\n${cur ? `الحالي: <b>${escapeHtml(cur)}</b>` : "لا يوجد مورد مثبّت حالياً"}`,
              kb,
              true
            ).catch(() => {});
          }
          res.status(200).send("OK");
          return;
        }

        if (isAdmin && (text === TG_BTN_PENDING_SUMMARY || text.startsWith("/summary"))) {
          const session = await getAdminBotSession(db);
          await handleAdminPendingSummary(db, chatId, session);
          res.status(200).send("OK");
          return;
        }

        if (isAdmin && (text === TG_BTN_APPROVE_ALL || text.startsWith("/approveall"))) {
          const session = await getAdminBotSession(db);
          await handleAdminBatchApproveAll(db, chatId, session, config);
          res.status(200).send("OK");
          return;
        }

        if (isAdmin && (text === TG_BTN_CLEAN_CHAT || text.startsWith("/clean"))) {
          await handleAdminCleanChat(db, chatId);
          res.status(200).send("OK");
          return;
        }

        if (isAdmin && text.startsWith("/clear")) {
          await setAdminActiveSupplier(db, null);
          await sendTelegramMessageTracked(
            db,
            chatId,
            "✅ تم إلغاء تثبيت المورد النشط وتصفير العداد.",
            ADMIN_REPLY_KEYBOARD,
            true
          ).catch(() => {});
          res.status(200).send("OK");
          return;
        }

        // 1. استقبال الصور (صورة عادية أو ملف صورة)
        const hasPhoto =
          (Array.isArray(msg.photo) && msg.photo.length > 0) ||
          (msg.document && (msg.document.mime_type || "").toString().startsWith("image/"));
        if (hasPhoto) {
          await handleTelegramCatalogPhoto(db, msg, config);
          res.status(200).send("OK");
          return;
        }

        // 2. استقبال ملفات الـ PDF (كتالوجات وقوائم أسعار الموردين)
        const hasPdf = Boolean(extractPdfPayloadFromMessage(msg));
        if (hasPdf) {
          await handleTelegramCatalogPdf(db, msg, config);
          res.status(200).send("OK");
          return;
        }

        // 3. استقبال النصوص: تعديل سعر الجملة أولاً، وإلا تحليل كقائمة أسعار نصية
        if (text) {
          if (isAdmin) {
            const session = await getAdminBotSession(db);
            if (session.awaitingPriceEdit) {
              const handled = await handleAdminPriceEditInput({
                db,
                chatId,
                rawText: text,
                session,
                config,
              });
              if (handled) {
                res.status(200).send("OK");
                return;
              }
            }
          }

          if (looksLikePriceListText(text)) {
            await handleTelegramCatalogText(db, msg, config);
          }
        }

        res.status(200).send("OK");
        return;
      }

      const cb = update.callback_query;
      if (!cb || !cb.data) {
        res.status(200).send("OK");
        return;
      }

      const parts = cb.data.toString().split(":");
      const action = parts[0] || "";
      const senderChatId = (cb.message?.chat?.id ?? cb.from?.id ?? "").toString().trim();
      const cbMsgId = cb.message?.message_id || null;
      const cbIsPhoto = Array.isArray(cb.message?.photo) && cb.message.photo.length > 0;
      const isAdmin = adminChatId !== "" && senderChatId === adminChatId;

      let answerText = "طلب غير صالح";
      let shouldRemoveKeyboard = false;
      let suppressFooterMessage = false;

      if (action === "od_stg_mkt") {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          if (token && cb.id) {
            await axios
              .post(
                `https://api.telegram.org/bot${token}/answerCallbackQuery`,
                { callback_query_id: cb.id, text: "🔍 جاري فحص أسعار المتاجر المصرية..." },
                { timeout: 10000 }
              )
              .catch(() => {});
          }
          await handleAdminMarketPriceCallback({
            db,
            chatId: senderChatId,
            messageId: cbMsgId,
            isPhoto: cbIsPhoto,
            stagingId: (parts[1] || "").trim(),
          });
          res.status(200).send("OK");
          return;
        }
      } else if (action === "od_stg_ep") {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          const stagingId = (parts[1] || "").trim();
          const stgSnap = await db.collection(ON_DEMAND_COLLECTIONS.staging).doc(stagingId).get();
          const itemName = stgSnap.exists ? (stgSnap.data()?.selectedName || "").toString().trim() : "";

          const promptMsgId = await sendTelegramMessageTracked(
            db,
            senderChatId,
            `✏️ <b>تعديل سعر الجملة</b>\nالمنتج: <b>${escapeHtml(itemName)}</b>\nأرسل الآن سعر الجملة الجديد (رقم فقط، مثال: <code>450</code>):`,
            { inline_keyboard: [[{ text: "❌ إلغاء التعديل", callback_data: "od_adm_canep" }]] },
            true
          ).catch(() => null);

          await db
            .collection(ON_DEMAND_COLLECTIONS.settings)
            .doc(TG_ADMIN_SESSION_DOC)
            .set(
              {
                awaitingPriceEdit: {
                  stagingId,
                  cardMessageId: cbMsgId,
                  cardIsPhoto: cbIsPhoto,
                  promptMessageId: promptMsgId,
                  createdAtMs: Date.now(),
                },
                updatedAt: admin.firestore.Timestamp.now(),
              },
              { merge: true }
            );
          answerText = "أرسل رقم سعر الجملة الآن";
          suppressFooterMessage = true;
        }
      } else if (action === "od_adm_canep") {
        if (isAdmin) {
          await db
            .collection(ON_DEMAND_COLLECTIONS.settings)
            .doc(TG_ADMIN_SESSION_DOC)
            .update({ awaitingPriceEdit: admin.firestore.FieldValue.delete() })
            .catch(() => {});
          if (cbMsgId) await deleteTelegramMessageSafe(senderChatId, cbMsgId);
          answerText = "تم إلغاء تعديل السعر";
          suppressFooterMessage = true;
        }
      } else if (action === "od_adm_appall") {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          if (token && cb.id) {
            await axios
              .post(
                `https://api.telegram.org/bot${token}/answerCallbackQuery`,
                { callback_query_id: cb.id, text: "⏳ جاري اعتماد الدفعة..." },
                { timeout: 10000 }
              )
              .catch(() => {});
          }
          if (cbMsgId) await clearTelegramInlineKeyboard(senderChatId, cbMsgId);
          const session = await getAdminBotSession(db);
          await handleAdminBatchApproveAll(db, senderChatId, session, config);
          res.status(200).send("OK");
          return;
        }
      } else if (action === "od_adm_appbatch") {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          const batchId = parts.slice(1).join(":").trim();
          if (token && cb.id) {
            await axios
              .post(
                `https://api.telegram.org/bot${token}/answerCallbackQuery`,
                { callback_query_id: cb.id, text: "⏳ جاري اعتماد الدفعة بالكامل..." },
                { timeout: 10000 }
              )
              .catch(() => {});
          }
          if (cbMsgId) await clearTelegramInlineKeyboard(senderChatId, cbMsgId);
          await handleAdminBatchApproveByBatchId(db, senderChatId, batchId, config);
          res.status(200).send("OK");
          return;
        }
      } else if (action === "od_adm_rejbatch") {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          const batchId = parts.slice(1).join(":").trim();
          if (token && cb.id) {
            await axios
              .post(
                `https://api.telegram.org/bot${token}/answerCallbackQuery`,
                { callback_query_id: cb.id, text: "🗑️ جاري رفض الدفعة..." },
                { timeout: 10000 }
              )
              .catch(() => {});
          }
          if (cbMsgId) await clearTelegramInlineKeyboard(senderChatId, cbMsgId);
          await handleAdminBatchRejectByBatchId(db, senderChatId, batchId);
          res.status(200).send("OK");
          return;
        }
      } else if (action === "od_adm_clean") {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          if (token && cb.id) {
            await axios
              .post(
                `https://api.telegram.org/bot${token}/answerCallbackQuery`,
                { callback_query_id: cb.id, text: "🧹 جاري تنظيف الشات..." },
                { timeout: 10000 }
              )
              .catch(() => {});
          }
          await handleAdminCleanChat(db, senderChatId);
          res.status(200).send("OK");
          return;
        }
      } else if (
        action === "od_adm_menu" ||
        action === "od_adm_clear" ||
        action === "od_adm_sup" ||
        action === "od_adm_p"
      ) {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else if (action === "od_adm_menu") {
          const suppliers = await getActiveSuppliersList(db);
          if (suppliers.length === 0) {
            answerText = "لا يوجد موردون نشطون حالياً";
          } else {
            const kb = buildSuppliersKeyboard(suppliers, "od_adm_sup");
            kb.inline_keyboard.push([{ text: "❌ إلغاء تثبيت المورد", callback_data: "od_adm_clear" }]);
            await sendTelegramMessageTracked(
              db,
              senderChatId,
              "🏪 <b>اختر المورد النشط للدفعة القادمة:</b>",
              kb,
              true
            ).catch(() => {});
            answerText = "تم عرض قائمة الموردين";
            suppressFooterMessage = true;
          }
        } else if (action === "od_adm_clear") {
          await setAdminActiveSupplier(db, null);
          answerText = "تم إلغاء تثبيت المورد النشط";
          shouldRemoveKeyboard = true;
        } else if (action === "od_adm_sup") {
          const picked = (await getActiveSuppliersList(db)).find((s) => s.id === (parts[1] || "").trim());
          if (!picked) {
            answerText = "المورد غير موجود أو موقوف";
          } else {
            await setAdminActiveSupplier(db, picked);
            answerText = `✅ المورد النشط الآن: ${picked.name} — ابعت الصور أو الـ PDF أو قائمة الأسعار الآن`;
            shouldRemoveKeyboard = true;
          }
        } else if (action === "od_adm_p") {
          const pendingKey = (parts[1] || "").trim();
          const picked = (await getActiveSuppliersList(db)).find((s) => s.id === (parts[2] || "").trim());
          const session = await getAdminBotSession(db);
          const pendingItem = session.pendingPhotos?.[pendingKey];

          if (!picked || !pendingItem) {
            answerText = "انتهت صلاحية العنصر المعلّق، أعد إرساله بعد اختيار المورد";
            shouldRemoveKeyboard = true;
          } else {
            await setAdminActiveSupplier(db, picked);
            await db
              .collection(ON_DEMAND_COLLECTIONS.settings)
              .doc(TG_ADMIN_SESSION_DOC)
              .update({ [`pendingPhotos.${pendingKey}`]: admin.firestore.FieldValue.delete() })
              .catch(() => {});

            if (cbMsgId) await deleteTelegramMessageSafe(senderChatId, cbMsgId);
            if (token && cb.id) {
              await axios
                .post(
                  `https://api.telegram.org/bot${token}/answerCallbackQuery`,
                  { callback_query_id: cb.id, text: `⏳ جاري التحليل للمورد ${picked.name}...` },
                  { timeout: 10000 }
                )
                .catch(() => {});
            }

            const kind = (pendingItem.kind || "photo").toString();
            if (kind === "pdf") {
              await processTelegramPdfForSupplier({
                db,
                supplier: picked,
                fileId: pendingItem.fileId,
                fileUniqueId: pendingItem.fileUniqueId,
                fileSize: Number(pendingItem.fileSize || 0),
                fileName: (pendingItem.fileName || "catalog.pdf").toString(),
                rawCaption: (pendingItem.rawCaption || "").toString(),
                replyChatId: senderChatId,
                adminChatId,
                isSentByAdmin: true,
                autoDetectedSource: false,
              });
            } else if (kind === "text") {
              await processTelegramTextCatalogForSupplier({
                db,
                supplier: picked,
                rawText: (pendingItem.rawText || "").toString(),
                replyChatId: senderChatId,
                adminChatId,
                isSentByAdmin: true,
                autoDetectedSource: false,
              });
            } else {
              await processTelegramPhotoForSupplier({
                db,
                supplier: picked,
                fileId: pendingItem.fileId,
                fileUniqueId: pendingItem.fileUniqueId,
                fileSize: Number(pendingItem.fileSize || 0),
                isDocument: pendingItem.isDocument === true,
                rawCaption: (pendingItem.rawCaption || "").toString(),
                replyChatId: senderChatId,
                adminChatId,
                isSentByAdmin: true,
                autoDetectedSource: false,
              });
            }

            res.status(200).send("OK");
            return;
          }
        }
      } else if (
        action === "od_stg_ok" ||
        action === "od_stg_mrg" ||
        action === "od_stg_no" ||
        action === "od_stg_cmp"
      ) {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          const overridePrice = action === "od_stg_cmp" ? Number(parts[2] || 0) : 0;
          const stgRes = await handleAdminStagingCallback({
            db,
            action,
            stagingId: (parts[1] || "").trim(),
            config,
            overrideSellingPrice: overridePrice,
          });
          answerText = stgRes.message;
          shouldRemoveKeyboard = stgRes.clearButtons;

          if (stgRes.deleteCard && cbMsgId) {
            await deleteTelegramMessageSafe(senderChatId, cbMsgId);
            shouldRemoveKeyboard = false;
            suppressFooterMessage = true;
          } else if (stgRes.ok && stgRes.cardStamp && stgRes.item && cbMsgId) {
            const stampedCaption = buildStagingCardCaption(
              stgRes.item,
              stgRes.item.marketPriceSnapshot || null,
              stgRes.cardStamp
            );
            await editTelegramCardMessage(
              senderChatId,
              cbMsgId,
              cbIsPhoto,
              stampedCaption,
              { inline_keyboard: [] }
            );
            shouldRemoveKeyboard = false;
            suppressFooterMessage = true;
          }
        }
      } else {
        const orderId = (parts[1] || "").trim();
        const supplierId = (parts[2] || "").trim();

        if (orderId && senderChatId) {
          const orderRef = db.collection(ON_DEMAND_COLLECTIONS.orders).doc(orderId);
          const txResult = await db.runTransaction(async (tx) => {
            const orderSnap = await tx.get(orderRef);
            if (!orderSnap.exists) return { message: "الأوردر غير موجود", clearButtons: true };

            const order = orderSnap.data() || {};
            const code = order.orderNumber ? `OD-${order.orderNumber}` : orderId.slice(0, 8);
            const nowTs = admin.firestore.Timestamp.now();

            if (action === "od_sup_ok" || action === "od_sup_no") {
              if (!supplierId || order.activeSupplierId !== supplierId) {
                return { message: "هذا الطلب لم يعد مسنداً لهذا المورد", clearButtons: true };
              }
              const supRef = db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(supplierId);
              const supSnap = await tx.get(supRef);
              if (!supSnap.exists) return { message: "حساب المورد غير موجود", clearButtons: false };

              const registeredChatId = (supSnap.data()?.telegramChatId || "").toString().trim();
              if (!registeredChatId || registeredChatId !== senderChatId) {
                return { message: "⛔ غير مصرح لك بالرد على هذا الطلب", clearButtons: false };
              }
              if (!["pending", "awaitingSupplier", "escalatedToBackup"].includes(order.status)) {
                return { message: `ℹ️ تم تسجيل رد سابق للطلب ${code} بالفعل`, clearButtons: true };
              }

              if (action === "od_sup_ok") {
                tx.update(orderRef, {
                  status: order.assignedRunnerId ? "runnerAssigned" : "supplierConfirmed",
                  slaExpiresAt: null,
                  supplierConfirmedAt: nowTs,
                  updatedAt: nowTs,
                });
                tx.update(supRef, {
                  totalOrdersConfirmed: admin.firestore.FieldValue.increment(1),
                  pendingBalance: admin.firestore.FieldValue.increment(
                    odRoundMoney(order.totalWholesaleCost || 0)
                  ),
                  updatedAt: nowTs,
                });
                return { message: `✅ تم تأكيد حجز ${code}`, clearButtons: true };
              } else {
                tx.update(orderRef, { status: "rescueNeeded", slaExpiresAt: null, updatedAt: nowTs });
                tx.update(supRef, {
                  totalOrdersRejected: admin.firestore.FieldValue.increment(1),
                  updatedAt: nowTs,
                });
                return { message: `تم تسجيل اعتذار المورد لـ ${code}`, clearButtons: true };
              }
            }

            if (action === "od_run_pickup") {
              const runnerId = (order.assignedRunnerId || "").toString().trim();
              if (!runnerId) return { message: "لا يوجد مندوب مسند لهذا الطلب", clearButtons: true };

              const runRef = db.collection(ON_DEMAND_COLLECTIONS.runners).doc(runnerId);
              const runSnap = await tx.get(runRef);
              if (!runSnap.exists) return { message: "حساب المندوب غير موجود", clearButtons: false };

              const registeredChatId = (runSnap.data()?.telegramChatId || "").toString().trim();
              if (!registeredChatId || registeredChatId !== senderChatId) {
                return { message: "⛔ غير مصرح لك بتحديث هذا الطلب", clearButtons: false };
              }
              if (!["runnerAssigned", "supplierConfirmed"].includes(order.status)) {
                return { message: `ℹ️ تم تسجيل استلام ${code} مسبقاً أو تغيّرت حالته`, clearButtons: true };
              }

              tx.update(orderRef, { status: "pickedUpFromSupplier", pickedUpAt: nowTs, updatedAt: nowTs });
              return { message: `📥 تم تسجيل استلام ${code}`, clearButtons: true };
            }

            return { message: "إجراء غير معروف", clearButtons: false };
          });

          answerText = txResult.message;
          shouldRemoveKeyboard = txResult.clearButtons;
        }
      }

      if (token && cb.id) {
        await axios
          .post(
            `https://api.telegram.org/bot${token}/answerCallbackQuery`,
            { callback_query_id: cb.id, text: answerText.slice(0, 190) },
            { timeout: 10000 }
          )
          .catch(() => {});

        if (shouldRemoveKeyboard && cbMsgId) {
          await clearTelegramInlineKeyboard(senderChatId, cbMsgId);
        }

        if (!suppressFooterMessage && senderChatId) {
          await sendTelegramMessageTracked(
            db,
            senderChatId,
            `✔️ <b>${escapeHtml(answerText)}</b>`,
            isAdmin ? ADMIN_REPLY_KEYBOARD : null,
            isAdmin
          ).catch(() => {});
        }
      }

      res.status(200).send("OK");
    } catch (err) {
      console.error("Telegram Webhook Error:", err.message);
      res.status(200).send("OK");
    }
  }
);

// =======================================================
// 12. [On-Demand] مزامنة كتالوج المورد من Google Sheet (محمية من SSRF + دقة أفضل مورد)
// =======================================================
function buildVerifiedGoogleSheetCsvUrl(rawUrl) {
  const trimmed = (rawUrl || "").toString().trim();
  let parsed;
  try {
    parsed = new URL(trimmed);
  } catch (_) {
    return null;
  }

  if (parsed.protocol !== "https:" || parsed.hostname !== "docs.google.com") {
    return null;
  }

  const match = /^\/spreadsheets\/d\/([a-zA-Z0-9-_]{10,120})/.exec(parsed.pathname);
  if (!match || !match[1]) {
    return null;
  }

  const gidFromQuery = parsed.searchParams.get("gid");
  const gidFromHash = /gid=(\d+)/.exec(parsed.hash || "");
  const gid = /^\d+$/.test(gidFromQuery || "")
    ? gidFromQuery
    : gidFromHash
    ? gidFromHash[1]
    : "0";

  return `https://docs.google.com/spreadsheets/d/${match[1]}/export?format=csv&gid=${gid}`;
}

function parseSimpleCsvLine(line) {
  const result = [];
  let cur = "";
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === '"') {
      inQuotes = !inQuotes;
    } else if (ch === "," && !inQuotes) {
      result.push(cur.trim());
      cur = "";
    } else {
      cur += ch;
    }
  }
  result.push(cur.trim());
  return result;
}

exports.syncOnDemandSupplierSheet = onCall({ timeoutSeconds: 60 }, async (request) => {
  await requireAdminOrScreens(request, ["manageProducts", "aiPurchase"]);

  const supplierId = (request.data?.supplierId || "").toString().trim();
  if (!supplierId) {
    throw new HttpsError("invalid-argument", "supplierId مطلوب");
  }

  const db = admin.firestore();
  const supRef = db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(supplierId);
  const supSnap = await supRef.get();
  if (!supSnap.exists) {
    throw new HttpsError("not-found", "المورد غير موجود");
  }

  const supplier = supSnap.data() || {};
  if (!supplier.googleSheetUrl) {
    throw new HttpsError("failed-precondition", "لا يوجد رابط Google Sheet مسجل لهذا المورد");
  }

  const csvUrl = buildVerifiedGoogleSheetCsvUrl(supplier.googleSheetUrl);
  if (!csvUrl) {
    throw new HttpsError(
      "invalid-argument",
      "رابط الشيت غير صالح — يجب أن يكون رابط Google Sheets رسمي يبدأ بـ https://docs.google.com/spreadsheets/d/"
    );
  }

  const cfgSnap = await db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(ON_DEMAND_COLLECTIONS.mainConfigDoc)
    .get();
  const config = cfgSnap.exists ? cfgSnap.data() || {} : {};
  const maxChangePct = Number(config.priceSanityMaxChangePercent ?? 25);

  const resp = await axios.get(csvUrl, {
    timeout: 20000,
    maxRedirects: 5,
    maxContentLength: 5 * 1024 * 1024,
  });

  const rows = resp.data
    .toString()
    .split(/\r?\n/)
    .filter((r) => r.trim().length > 0);
  if (rows.length <= 1) {
    return { updatedCount: 0, stagingCount: 0, quarantinedCount: 0 };
  }

  const headers = parseSimpleCsvLine(rows[0]).map((h) => h.toLowerCase());
  const nameIdx = headers.findIndex((h) =>
    ["name", "product", "title", "الاسم", "المنتج"].includes(h)
  );
  const priceIdx = headers.findIndex((h) =>
    ["price", "wholesale", "cost", "السعر", "الجملة"].includes(h)
  );
  const brandIdx = headers.findIndex((h) => ["brand", "الماركة"].includes(h));
  const modelIdx = headers.findIndex((h) => ["model", "sku", "الموديل"].includes(h));

  if (nameIdx === -1 || priceIdx === -1) {
    throw new HttpsError(
      "invalid-argument",
      "يجب أن يحتوي الشيت على عمودي الاسم (name) والسعر (price)"
    );
  }

  const prodSnap = await db.collection(ON_DEMAND_COLLECTIONS.products).get();
  let updatedCount = 0;
  let stagingCount = 0;
  let quarantinedCount = 0;
  const now = admin.firestore.FieldValue.serverTimestamp();

  for (let i = 1; i < rows.length; i++) {
    const cols = parseSimpleCsvLine(rows[i]);
    const name = (cols[nameIdx] || "").toString().trim();
    const price = odRoundMoney(
      Number((cols[priceIdx] || "0").toString().replace(/[^0-9.]/g, ""))
    );
    if (!name || !Number.isFinite(price) || price <= 0) continue;

    const brand = brandIdx >= 0 ? (cols[brandIdx] || "").toString().trim() : "";
    const modelNumber = modelIdx >= 0 ? (cols[modelIdx] || "").toString().trim() : "";
    const normKey = odNormalizeKey(brand, modelNumber);

    const matchedDoc = prodSnap.docs.find((d) => {
      const pd = d.data() || {};
      if (pd.isArchived === true) return false;
      if (normKey && pd.normalizedMatchKey === normKey) return true;
      return (pd.name || "").toString().trim().toLowerCase() === name.toLowerCase();
    });

    if (matchedDoc) {
      const pd = matchedDoc.data() || {};
      const offers = Array.isArray(pd.supplierOffers) ? [...pd.supplierOffers] : [];
      const idx = offers.findIndex((o) => o.supplierId === supplierId);
      const prevPrice = idx >= 0 ? Number(offers[idx].wholesalePrice || 0) : 0;

      const isAnomaly =
        prevPrice > 0 && (Math.abs(price - prevPrice) / prevPrice) * 100 > maxChangePct;
      if (isAnomaly) {
        const msgHash = odComputeHash(`sheet_q|${supplierId}|${name}|${price}`);
        if (await isStagingHashActive(db, msgHash)) continue;

        quarantinedCount++;
        stagingCount++;
        await db.collection(ON_DEMAND_COLLECTIONS.staging).add({
          type: "quarantinePriceAnomaly",
          status: "pending",
          supplierId,
          supplierName: supplier.name || "",
          sourceType: "googleSheet",
          messageHash: msgHash,
          cleanImages: [],
          aiNameSuggestions: [name],
          selectedName: name,
          brand,
          modelNumber,
          normalizedMatchKey: normKey,
          suggestedCategory: pd.category || "Uncategorized",
          suggestedSubCategory: pd.subCategory || "Uncategorized",
          extractedWholesalePrice: price,
          previousWholesalePrice: prevPrice,
          calculatedSellingPrice: odCalculateSelling(
            price,
            config,
            supplier.customProfitPercent ?? null,
            supplier.customMinProfitFloorEgp ?? null
          ),
          aiConfidenceScore: 1.0,
          matchedExistingProductId: matchedDoc.id,
          matchedExistingProductName: pd.name || name,
          createdAt: now,
          updatedAt: now,
        });
        continue;
      }

      const newOffer = {
        ...(idx >= 0 ? offers[idx] : {}),
        supplierId,
        supplierName: supplier.name || "",
        wholesalePrice: price,
        previousWholesalePrice: prevPrice > 0 ? prevPrice : price,
        supplierReliabilityScore: Number(supplier.reliabilityScore ?? 85),
        isAvailable: true,
        isSupplierActive: supplier.isActive !== false,
        lastSyncedAt: admin.firestore.Timestamp.now(),
      };
      if (idx >= 0) offers[idx] = newOffer;
      else offers.push(newOffer);

      const bestOffer = pickBestOffer(offers) || newOffer;
      const bestWholesale = Number(bestOffer.wholesalePrice || price);
      const bestIsCurrentSupplier = bestOffer.supplierId === supplierId;
      const bestSell = odCalculateSelling(
        bestWholesale,
        config,
        bestIsCurrentSupplier ? supplier.customProfitPercent ?? null : null,
        bestIsCurrentSupplier ? supplier.customMinProfitFloorEgp ?? null : null
      );

      await matchedDoc.ref.update({
        supplierOffers: offers,
        cachedBestWholesalePrice: bestWholesale,
        cachedBestSellingPrice:
          pd.manualPriceOverride && Number(pd.manualPriceOverride) > 0
            ? Number(pd.manualPriceOverride)
            : bestSell,
        cachedBestSupplierId: bestOffer.supplierId || supplierId,
        cachedBestSupplierName: bestOffer.supplierName || supplier.name || "",
        isFrozen: false,
        lastSyncedAt: admin.firestore.Timestamp.now(),
        updatedAt: admin.firestore.Timestamp.now(),
      });
      updatedCount++;
    } else {
      const msgHash = odComputeHash(`sheet_n|${supplierId}|${name}|${price}`);
      if (await isStagingHashActive(db, msgHash)) continue;

      stagingCount++;
      await db.collection(ON_DEMAND_COLLECTIONS.staging).add({
        type: "newItem",
        status: "pending",
        supplierId,
        supplierName: supplier.name || "",
        sourceType: "googleSheet",
        messageHash: msgHash,
        cleanImages: [],
        aiNameSuggestions: [name],
        selectedName: name,
        brand,
        modelNumber,
        normalizedMatchKey: normKey,
        suggestedCategory: "Uncategorized",
        suggestedSubCategory: "Uncategorized",
        extractedWholesalePrice: price,
        previousWholesalePrice: 0,
        calculatedSellingPrice: odCalculateSelling(
          price,
          config,
          supplier.customProfitPercent ?? null,
          supplier.customMinProfitFloorEgp ?? null
        ),
        aiConfidenceScore: 0.95,
        createdAt: now,
        updatedAt: now,
      });
    }
  }

  await supRef.update({
    lastSyncAt: admin.firestore.Timestamp.now(),
    updatedAt: admin.firestore.Timestamp.now(),
  });

  return { updatedCount, stagingCount, quarantinedCount };
});

// =======================================================
// 13. [On-Demand] فحص مهلة SLA للأوردرات (مع صمام أمان الهامش وTransaction) + فحص TTL
// =======================================================
exports.sweepOnDemandSlaAndTtl = onSchedule(
  {
    schedule: "every 5 minutes",
    secrets: ["TELEGRAM_BOT_TOKEN"],
    timeoutSeconds: 120,
  },
  async () => {
    const db = admin.firestore();
    const cfgSnap = await db
      .collection(ON_DEMAND_COLLECTIONS.settings)
      .doc(ON_DEMAND_COLLECTIONS.mainConfigDoc)
      .get();
    const config = cfgSnap.exists ? cfgSnap.data() || {} : {};
    const nowTs = admin.firestore.Timestamp.now();
    const nowMs = Date.now();
    const marginGuardrail = Number(
      config.minProfitMarginGuardrailEgp ?? config.minProfitFloorEgp ?? 30
    );

    const awaitingSnap = await db
      .collection(ON_DEMAND_COLLECTIONS.orders)
      .where("status", "in", ["awaitingSupplier", "escalatedToBackup"])
      .get();

    for (const doc of awaitingSnap.docs) {
      const initialOrder = doc.data() || {};
      const exp = initialOrder.slaExpiresAt;
      if (!exp || typeof exp.toMillis !== "function" || exp.toMillis() > nowMs) {
        continue;
      }

      const failedSupId = (initialOrder.activeSupplierId || "").toString().trim();
      const items = Array.isArray(initialOrder.items) ? initialOrder.items : [];
      const primaryItem = items[0] || {};
      const attempted = new Set(
        Array.isArray(primaryItem.attemptedSupplierIds)
          ? primaryItem.attemptedSupplierIds
          : []
      );
      if (failedSupId) attempted.add(failedSupId);

      let backupOffer = null;
      if (primaryItem.productId) {
        const pSnap = await db
          .collection(ON_DEMAND_COLLECTIONS.products)
          .doc(primaryItem.productId)
          .get();
        if (pSnap.exists) {
          const pd = pSnap.data() || {};
          const offers = Array.isArray(pd.supplierOffers) ? pd.supplierOffers : [];
          backupOffer =
            offers
              .filter(
                (o) =>
                  o.isAvailable !== false &&
                  o.isSupplierActive !== false &&
                  Number(o.wholesalePrice || 0) > 0 &&
                  !attempted.has(o.supplierId)
              )
              .sort(
                (a, b) =>
                  Number(a.wholesalePrice || 0) - Number(b.wholesalePrice || 0)
              )[0] || null;
        }
      }

      const escalationInfo = await db.runTransaction(async (tx) => {
        const freshSnap = await tx.get(doc.ref);
        if (!freshSnap.exists) return null;

        const order = freshSnap.data() || {};
        if (!["awaitingSupplier", "escalatedToBackup"].includes(order.status)) {
          return null;
        }
        const freshExp = order.slaExpiresAt;
        if (!freshExp || typeof freshExp.toMillis !== "function" || freshExp.toMillis() > nowMs) {
          return null;
        }

        if (failedSupId) {
          const failedSupRef = db
            .collection(ON_DEMAND_COLLECTIONS.suppliers)
            .doc(failedSupId);
          tx.update(failedSupRef, {
            totalOrdersTimedOut: admin.firestore.FieldValue.increment(1),
            updatedAt: nowTs,
          });
        }

        if (backupOffer) {
          const currentItems = Array.isArray(order.items) ? order.items : [];
          const updatedItems = currentItems.map((it, idx) =>
            idx === 0
              ? {
                  ...it,
                  supplierId: backupOffer.supplierId,
                  supplierName: backupOffer.supplierName,
                  unitWholesaleCost: odRoundMoney(backupOffer.wholesalePrice || 0),
                  attemptedSupplierIds: [...attempted, backupOffer.supplierId],
                  supplierItemStatus: "pending",
                }
              : it
          );

          const newTotalWholesale = odRoundMoney(
            updatedItems.reduce(
              (sum, it) =>
                sum +
                Number(it.effectiveUnitWholesale ?? it.unitWholesaleCost ?? 0) *
                  Number(it.quantity || 1),
              0
            )
          );

          const totalSelling = Number(order.totalSellingAmount || 0);
          const runnerExp = Number(order.runnerExpense || 0);
          const shippingExp = Number(order.shippingExpense || 0);
          const otherExp = Number(order.otherExpenses || 0);
          const projectedProfit = odRoundMoney(
            totalSelling - newTotalWholesale - runnerExp - shippingExp - otherExp
          );

          if (totalSelling > 0 && projectedProfit < marginGuardrail) {
            tx.update(doc.ref, {
              status: "rescueNeeded",
              slaExpiresAt: null,
              notes: `تم إيقاف التصعيد التلقائي للمورد البديل (${backupOffer.supplierName}) لحماية الهامش (${projectedProfit} ج.م).`,
              updatedAt: nowTs,
            });
            return null;
          }

          const slaMins = Number(config.supplierSlaMinutes || 25);
          tx.update(doc.ref, {
            status: "escalatedToBackup",
            items: updatedItems,
            totalWholesaleCost: newTotalWholesale,
            activeSupplierId: backupOffer.supplierId,
            activeSupplierName: backupOffer.supplierName,
            slaExpiresAt: admin.firestore.Timestamp.fromMillis(
              nowMs + slaMins * 60 * 1000
            ),
            escalationCount: Number(order.escalationCount || 0) + 1,
            updatedAt: nowTs,
          });

          return {
            orderId: doc.id,
            code: order.orderNumber ? `OD-${order.orderNumber}` : doc.id.slice(0, 8),
            backupSupplierId: backupOffer.supplierId,
            backupSupplierName: backupOffer.supplierName || "",
            updatedItems,
            newTotalWholesale,
          };
        }

        tx.update(doc.ref, {
          status: "rescueNeeded",
          slaExpiresAt: null,
          updatedAt: nowTs,
        });
        return null;
      });

      if (escalationInfo) {
        const backupSupSnap = await db
          .collection(ON_DEMAND_COLLECTIONS.suppliers)
          .doc(escalationInfo.backupSupplierId)
          .get();
        const backupChatId = backupSupSnap.exists
          ? (backupSupSnap.data()?.telegramChatId || "").toString().trim()
          : "";

        if (backupChatId) {
          const itemLines = escalationInfo.updatedItems
            .map(
              (i) =>
                `• <b>${escapeHtml(i.productName || "منتج")}</b> — الكمية: <b>${Number(i.quantity || 1)}</b> — الجملة: <b>${odRoundMoney(i.unitWholesaleCost || 0)}</b> ج.م`
            )
            .join("\n");
          const msg =
            `⚡ <b>طلب حجز بضاعة (تصعيد تلقائي) — RAMY STORE</b>\n` +
            `كود الأوردر: <b>${escapeHtml(escalationInfo.code)}</b>\n` +
            `المورد: ${escapeHtml(escalationInfo.backupSupplierName)}\n` +
            `-----------------\n` +
            `${itemLines}\n` +
            `-----------------\n` +
            `إجمالي الجملة: <b>${escalationInfo.newTotalWholesale}</b> ج.م\n` +
            `يرجى تأكيد التوفر أو الاعتذار خلال المهلة المحددة:`;
          const keyboard = {
            inline_keyboard: [
              [
                {
                  text: "✅ متاح ومحجوز",
                  callback_data: `od_sup_ok:${escalationInfo.orderId}:${escalationInfo.backupSupplierId}`,
                },
                {
                  text: "❌ غير متاح / بديل",
                  callback_data: `od_sup_no:${escalationInfo.orderId}:${escalationInfo.backupSupplierId}`,
                },
              ],
            ],
          };
          await sendTelegramMessage(backupChatId, msg, keyboard).catch(() => {});
        }
      }
    }

    if (config.autoFreezeDisappearedItems !== false) {
      const catTtl = config.categoryTtlHours || {};
      const defaultTtl = Number(config.defaultTtlHours || 72);
      const prodSnap = await db
        .collection(ON_DEMAND_COLLECTIONS.products)
        .where("isArchived", "==", false)
        .where("isActive", "==", true)
        .where("isFrozen", "==", false)
        .get();

      for (const doc of prodSnap.docs) {
        const pd = doc.data() || {};
        const offers = Array.isArray(pd.supplierOffers) ? pd.supplierOffers : [];
        const hasConsignment = offers.some(
          (o) => o.isConsignment === true && Number(o.consignmentQty || 0) > 0
        );
        if (hasConsignment) continue;

        const ttlHours = Number(catTtl[pd.category] ?? defaultTtl);
        const maxAgeMs = ttlHours * 3600 * 1000;
        const hasFreshOffer = offers.some((o) => {
          if (o.isAvailable === false || o.isSupplierActive === false) return false;
          const sync = o.lastSyncedAt;
          if (!sync || typeof sync.toMillis !== "function") return false;
          return nowMs - sync.toMillis() <= maxAgeMs;
        });

        if (!hasFreshOffer) {
          await doc.ref.update({
            isFrozen: true,
            updatedAt: nowTs,
          });
        }
      }
    }
  }
);

// =======================================================
// 14. محلل مقارنة المنتجات وسكريبت الريفيوهات بالـ AI (للإدارة وموظفي المنتجات)
// =======================================================
exports.compareProductsWithAi = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 90 },
  async (request) => {
    await requireAdminOrScreens(request, ["manageProducts", "aiPurchase", "manualPurchase"]);

    const rawProducts = Array.isArray(request.data?.products) ? request.data.products : [];
    if (rawProducts.length < 2 || rawProducts.length > 6) {
      throw new HttpsError(
        "invalid-argument",
        "يجب اختيار من منتجين إلى 6 منتجات للمقارنة."
      );
    }

    const apiKey = (process.env.GEMINI_API_KEY || "").trim();
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    const storeName = (request.data?.storeName || "RAMY STORE").toString().trim().slice(0, 60);
    const language = (request.data?.language || "ar").toString().trim().toLowerCase();
    const isArabic = language !== "en";

    const cleanProducts = rawProducts.map((p) => ({
      name: (p?.name || "").toString().trim().slice(0, 140),
      brand: (p?.brand || "").toString().trim().slice(0, 60),
      modelNumber: (p?.modelNumber || "").toString().trim().slice(0, 60),
      category: (p?.category || "").toString().trim().slice(0, 80),
      source: (p?.source || "").toString().trim(),
      sellingPriceEgp: odRoundMoney(Number(p?.sellingPrice || 0)),
      warranty: (p?.warranty || "").toString().trim().slice(0, 80),
      description: (p?.description || "").toString().trim().slice(0, 300),
    }));

    const systemInstruction = isArabic
      ? `
أنت خبير مراجعات تقنية وتسويق إلكتروني لمتجر ${storeName} في مصر (كمبيوتر، لابتوب، إلكترونيات، وإكسسوارات).
المطلوب مقارنة المنتجات المرسلة بذكاء وموضوعية وتقديم:
1. "summary": خلاصة تنفيذية قوية في 2-3 سطور توضح الفروقات الجوهرية وأفضل قيمة مقابل سعر.
2. "ranking": مصفوفة مرتّبة من الأفضل (rank: 1) للأقل، لكل منتج:
   - "rank": رقم الترتيب (1، 2، ...)
   - "name": اسم المنتج
   - "score": تقييم من 10 (مثل 9.2)
   - "bestFor": الفئة أو العميل الأنسب له (مثال: "أفضل قيمة اقتصادية"، "للألعاب والشغل التقيل")
   - "pros": مصفوفة من 2 إلى 4 مميزات عملية واضحة
   - "cons": مصفوفة من 1 إلى 3 عيوب أو نقاط انتباه واقعية
3. "videoScript": سكريبت فيديو ريفيو ومقارنة جاهز للتصوير (45-75 ثانية) بالعامية المصرية الراقية الجذابة لمتجر ${storeName}، يشمل: (خطاف بداية قوي Hook + مقارنة سريعة بين المنتجات والأسعار + توصية واضحة لكل عميل + دعوة للشراء CTA من التطبيق). بدون ذكر أي أسعار جملة أو أسماء موردين!

أعد النتيجة بصيغة JSON صالحة فقط:
{
  "summary": "",
  "ranking": [
    {
      "rank": 1,
      "name": "",
      "score": 9.0,
      "bestFor": "",
      "pros": [""],
      "cons": [""]
    }
  ],
  "videoScript": ""
}
      `
      : `
You are a senior tech reviewer & e-commerce strategist for ${storeName} in Egypt.
Compare the provided products objectively and return ONLY valid JSON:
{
  "summary": "2-3 sentence executive summary",
  "ranking": [
    {
      "rank": 1,
      "name": "Product Name",
      "score": 9.0,
      "bestFor": "Best value / Best performance",
      "pros": ["..."],
      "cons": ["..."]
    }
  ],
  "videoScript": "Ready 60-second engaging review & comparison video script for ${storeName} (never mention wholesale costs or suppliers)"
}
      `;

    try {
      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;
      const res = await axios.post(
        url,
        {
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents: [{ parts: [{ text: JSON.stringify({ products: cleanProducts }) }] }],
        },
        { headers: { "Content-Type": "application/json" }, timeout: 75000 }
      );

      const rawText = res.data?.candidates?.[0]?.content?.parts?.[0]?.text || "";
      const parsed = extractJsonSafely(rawText);

      const ranking = Array.isArray(parsed?.ranking)
        ? parsed.ranking.map((r, idx) => ({
            rank: Number(r?.rank || idx + 1),
            name: (r?.name || cleanProducts[idx]?.name || "").toString().trim(),
            score: Number(r?.score || 0) > 0 ? Number(r.score) : 8.0,
            bestFor: (r?.bestFor || "").toString().trim(),
            pros: Array.isArray(r?.pros)
              ? r.pros.map((x) => (x || "").toString().trim()).filter(Boolean)
              : [],
            cons: Array.isArray(r?.cons)
              ? r.cons.map((x) => (x || "").toString().trim()).filter(Boolean)
              : [],
          }))
        : [];

      return {
        summary: (parsed?.summary || "").toString().trim(),
        ranking,
        videoScript: (parsed?.videoScript || "").toString().trim(),
      };
    } catch (e) {
      const errMsg = e.response?.data?.error?.message || e.message;
      console.error("compareProductsWithAi Error:", errMsg);
      throw new HttpsError("internal", "تعذر إتمام المقارنة الذكية حالياً، حاول مرة أخرى.");
    }
  }
);