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

function extractJsonSafely(rawText) {
  const cleaned = (rawText || "")
    .toString()
    .replace(/```(?:json)?/gi, "")
    .replace(/```/g, "")
    .trim();

  try {
    return JSON.parse(cleaned);
  } catch (_) {
    const start = cleaned.indexOf("{");
    const end = cleaned.lastIndexOf("}");
    if (start !== -1 && end > start) {
      return JSON.parse(cleaned.slice(start, end + 1));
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

  const suggestions = Array.isArray(parsed.nameSuggestions)
    ? parsed.nameSuggestions.map((s) => (s || "").toString().trim()).filter(Boolean).slice(0, 3)
    : [];
  const price = Number(parsed.extractedWholesalePrice || 0);
  const rawConf = Number(parsed.confidence);
  const confidence = Number.isFinite(rawConf)
    ? Math.max(0, Math.min(1, rawConf))
    : 0.75;

  return {
    nameSuggestions: suggestions,
    nameAr: (parsed.nameAr || suggestions[0] || "").toString().trim(),
    nameEn: (parsed.nameEn || suggestions[0] || "").toString().trim(),
    brand: (parsed.brand || "").toString().trim(),
    modelNumber: (parsed.modelNumber || "").toString().trim(),
    extractedWholesalePrice: Number.isFinite(price) && price > 0 ? odRoundMoney(price) : 0,
    mainCategory: (parsed.mainCategory || "Uncategorized").toString().trim(),
    subCategory: (parsed.subCategory || "Uncategorized").toString().trim(),
    confidence,
  };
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

// =======================================================
// مساعدات داخلية: إدارة جلسة الأدمن + استقبال صور تيليجرام وواتساب + الاعتماد الفوري
// =======================================================
const TG_ADMIN_SESSION_DOC = "telegram_admin_session";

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
  const ref = db
    .collection(ON_DEMAND_COLLECTIONS.settings)
    .doc(TG_ADMIN_SESSION_DOC);
  await ref.set(
    {
      activeSupplierId: supplier ? supplier.id : "",
      activeSupplierName: supplier ? (supplier.name || "").toString().trim() : "",
      updatedAt: admin.firestore.Timestamp.now(),
    },
    { merge: true }
  );
}

function buildSuppliersKeyboard(suppliers, callbackPrefix) {
  const rows = [];
  for (let i = 0; i < suppliers.length; i += 2) {
    const pair = suppliers.slice(i, i + 2).map((s) => ({
      text: `🏪 ${(s.name || "مورد").toString().slice(0, 24)}`,
      callback_data: `${callbackPrefix}:${s.id}`,
    }));
    rows.push(pair);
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
      const fullName = `${origin.sender_user.first_name || ""} ${origin.sender_user.last_name || ""}`.trim();
      addVal(titles, fullName);
    }
    if (origin.sender_user_name) {
      addVal(titles, origin.sender_user_name);
    }
  }

  if (message.forward_from_chat) {
    addVal(ids, message.forward_from_chat.id);
    addVal(usernames, (message.forward_from_chat.username || "").replace(/^@/, "").toLowerCase());
    addVal(titles, message.forward_from_chat.title);
  }
  if (message.forward_from) {
    addVal(ids, message.forward_from.id);
    addVal(usernames, (message.forward_from.username || "").replace(/^@/, "").toLowerCase());
    const fullName = `${message.forward_from.first_name || ""} ${message.forward_from.last_name || ""}`.trim();
    addVal(titles, fullName);
  }

  return {
    ids: [...ids],
    usernames: [...usernames],
    titles: [...titles],
  };
}

function matchSupplierFromForward(suppliers, hints) {
  if (!hints || (hints.ids.length === 0 && hints.usernames.length === 0 && hints.titles.length === 0)) {
    return null;
  }

  for (const s of suppliers) {
    const chId = (s.telegramSourceChannelId || "").toString().trim();
    const chatId = (s.telegramChatId || "").toString().trim();
    const cleanChUser = chId.replace(/^@/, "").toLowerCase();

    if (chId && hints.ids.includes(chId)) return s;
    if (chatId && hints.ids.includes(chatId)) return s;
    if (cleanChUser && hints.usernames.includes(cleanChUser)) return s;
  }

  for (const s of suppliers) {
    const sName = (s.name || "").toString().trim().toLowerCase();
    if (sName.length < 3) continue;
    for (const t of hints.titles) {
      const tLow = t.toLowerCase();
      if (tLow === sName || tLow.includes(sName) || sName.includes(tLow)) {
        return s;
      }
    }
  }

  return null;
}

function extractPhotoPayloadFromMessage(message) {
  let fileId = "";
  let fileUniqueId = "";
  let fileSize = 0;

  if (Array.isArray(message.photo) && message.photo.length > 0) {
    const bestPhoto = message.photo[message.photo.length - 1];
    fileId = bestPhoto.file_id || "";
    fileUniqueId = bestPhoto.file_unique_id || fileId;
    fileSize = Number(bestPhoto.file_size || 0);
  } else if (
    message.document &&
    (message.document.mime_type || "").toString().startsWith("image/")
  ) {
    fileId = message.document.file_id || "";
    fileUniqueId = message.document.file_unique_id || fileId;
    fileSize = Number(message.document.file_size || 0);
  }

  return {
    fileId,
    fileUniqueId,
    fileSize,
    rawCaption: (message.caption || "").toString().trim().slice(0, 600),
  };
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

async function processTelegramPhotoForSupplier({
  db,
  supplier,
  fileId,
  fileUniqueId,
  fileSize,
  rawCaption,
  replyChatId,
  adminChatId,
  isSentByAdmin,
  autoDetectedSource = false,
}) {
  const token = getTelegramToken();
  const apiKey = (process.env.GEMINI_API_KEY || "").trim();
  const supplierId = supplier.id;

  if (fileSize > 8 * 1024 * 1024) {
    await sendTelegramMessage(
      replyChatId,
      "⚠️ حجم الصورة أكبر من 8 ميجابايت، يرجى إرسالها بحجم أصغر."
    ).catch(() => {});
    return;
  }

  const messageHash = odComputeHash(`tg|${supplierId}|${fileUniqueId}|${rawCaption}`);
  if (await isStagingHashActive(db, messageHash)) {
    await sendTelegramMessage(
      replyChatId,
      `ℹ️ هذه الصورة موجودة بالفعل في صندوق المراجعة للمورد <b>${escapeHtml(supplier.name || "")}</b> (تم تخطّي التكرار).`
    ).catch(() => {});
    return;
  }

  // جلب الصورة من تيليجرام
  const fileInfoRes = await axios.get(
    `https://api.telegram.org/bot${token}/getFile`,
    { params: { file_id: fileId }, timeout: 15000 }
  );
  const tgFilePath = fileInfoRes.data?.result?.file_path;
  if (!tgFilePath) {
    throw new Error("تعذر جلب مسار الصورة من تليجرام");
  }

  const imgRes = await axios.get(
    `https://api.telegram.org/file/bot${token}/${tgFilePath}`,
    {
      responseType: "arraybuffer",
      timeout: 25000,
      maxContentLength: 8 * 1024 * 1024,
    }
  );
  const imgBuffer = Buffer.from(imgRes.data);
  if (imgBuffer.length === 0 || imgBuffer.length > 8 * 1024 * 1024) {
    throw new Error("ملف الصورة غير صالح أو يتجاوز الحد المسموح");
  }

  // رفع الصورة إلى Firebase Storage داخل on_demand_staging
  const bucket = admin.storage().bucket();
  const safeUid = fileUniqueId.replace(/[^a-zA-Z0-9_-]/g, "").slice(0, 32) || "img";
  const storagePath = `on_demand_staging/${supplierId}/tg_${Date.now()}_${safeUid}.jpg`;
  const downloadToken = crypto.randomUUID();

  await bucket.file(storagePath).save(imgBuffer, {
    resumable: false,
    metadata: {
      contentType: "image/jpeg",
      metadata: {
        firebaseStorageDownloadTokens: downloadToken,
      },
    },
  });

  const sourceImageUrl =
    `https://firebasestorage.googleapis.com/v0/b/${bucket.name}/o/${encodeURIComponent(storagePath)}?alt=media&token=${downloadToken}`;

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
    const offers = Array.isArray(pd.supplierOffers) ? pd.supplierOffers : [];
    const existingOffer = offers.find((o) => o.supplierId === supplierId);
    if (existingOffer) {
      isSameSupplierMatch = true;
      previousWholesale = Number(existingOffer.wholesalePrice || 0);
      const isAnomaly =
        previousWholesale > 0 &&
        extractedWholesale > 0 &&
        (Math.abs(extractedWholesale - previousWholesale) / previousWholesale) * 100 >
          maxChangePct;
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

  const nowTs = admin.firestore.Timestamp.now();
  const docRef = db.collection(ON_DEMAND_COLLECTIONS.staging).doc();

  await docRef.set({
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
    matchedExistingBestWholesale: matchedDoc
      ? Number(matchedDoc.data()?.cachedBestWholesalePrice || 0)
      : 0,
    isSameSupplierMatch,
    notes: aiErrorNote,
    createdAt: nowTs,
    updatedAt: nowTs,
  });

  // 1. لو اللي بعت الصورة هو المورد مباشرة، نرد عليه برسالة تأكيد بسيطة
  if (!isSentByAdmin) {
    await sendTelegramMessage(
      replyChatId,
      aiFailed
        ? "📥 تم استلام الصورة وإرسالها لإدارة <b>RAMY STORE</b>."
        : `✅ تم استلام الكتالوج بنجاح:\n• <b>${escapeHtml(selectedName)}</b>`
    ).catch(() => {});
  }

  // 2. إرسال كارت الاعتماد السريع للأدمن (مع أزرار الاعتماد/الدمج/الرفض المباشرة)
  const targetAdminChat = isSentByAdmin ? replyChatId : adminChatId;
  if (!targetAdminChat) return;

  let statusTag = "🆕 منتج جديد";
  if (itemType === "priceUpdate") {
    statusTag = `🔄 تحديث سعر لنفس المورد (السابق: ${previousWholesale} ج.م)`;
  } else if (itemType === "quarantinePriceAnomaly") {
    statusTag = `⚠️ حجر صحي: فرق سعر كبير (السابق: ${previousWholesale} ج.م)`;
  } else if (itemType === "duplicateCandidate") {
    statusTag = `🔗 مورد بديل لمنتج موجود (${escapeHtml(matchedDoc?.data()?.name || "")})`;
  }

  const adminMsg = aiFailed
    ? `⚠️ <b>تم حفظ الصورة في صندوق المراجعة (تحتاج مراجعة يدوية)</b>\n` +
      `🏪 المورد: <b>${escapeHtml(supplier.name || "")}</b>\n` +
      `السبب: ${escapeHtml(aiErrorNote)}`
    : `📦 <b>تم تحليل صورة الكتالوج وحفظها في صندوق المراجعة</b>\n` +
      `🏪 المورد: <b>${escapeHtml(supplier.name || "")}</b>${autoDetectedSource ? " <i>(تعرّف تلقائي)</i>" : ""}\n` +
      `📌 الحالة: ${statusTag}\n` +
      `-----------------\n` +
      `• الاسم: <b>${escapeHtml(selectedName)}</b>\n` +
      `${brand ? `• الماركة: <b>${escapeHtml(brand)}</b>\n` : ""}` +
      `${modelNumber ? `• الموديل: <b>${escapeHtml(modelNumber)}</b>\n` : ""}` +
      `• القسم: <b>${escapeHtml(aiData?.mainCategory || "Uncategorized")}</b> / ${escapeHtml(aiData?.subCategory || "Uncategorized")}\n` +
      `• سعر الجملة: <b>${extractedWholesale > 0 ? `${extractedWholesale} ج.م` : "غير مكتوب في الصورة"}</b>\n` +
      `${calculatedSelling > 0 ? `• سعر البيع المقترح: <b>${calculatedSelling} ج.م</b>\n` : ""}` +
      `-----------------\n` +
      `${extractedWholesale > 0 ? "اختر الاعتماد المباشر أو راجعها وعدّلها من تطبيق الإدارة:" : "⚠️ أدخل سعر الجملة واعتمدها من صندوق الاستيراد في تطبيق الإدارة:"}`;

  const buttonsRow = [];
  if (!aiFailed && extractedWholesale > 0) {
    if (matchedDoc) {
      buttonsRow.push({
        text: isSameSupplierMatch ? "🔄 تحديث السعر بالكتالوج" : "🔗 دمج كمورد بديل",
        callback_data: `od_stg_mrg:${docRef.id}`,
      });
    } else {
      buttonsRow.push({
        text: "✅ اعتماد ونشر بالكتالوج",
        callback_data: `od_stg_ok:${docRef.id}`,
      });
    }
  }
  buttonsRow.push({
    text: "🗑️ رفض وحذف",
    callback_data: `od_stg_no:${docRef.id}`,
  });

  await sendTelegramMessage(targetAdminChat, adminMsg, {
    inline_keyboard: [
      buttonsRow,
      [{ text: "🏪 تغيير المورد النشط", callback_data: "od_adm_menu" }],
    ],
  }).catch(() => {});
}

async function handleTelegramCatalogPhoto(db, message, config) {
  const chatId = (message.chat?.id ?? "").toString().trim();
  if (!chatId) return;

  const adminChatId = (config.telegramAdminChatId || "").toString().trim();
  const isSentByAdmin = adminChatId !== "" && chatId === adminChatId;
  const payload = extractPhotoPayloadFromMessage(message);
  if (!payload.fileId) return;

  const activeSuppliers = await getActiveSuppliersList(db);

  // مسار (أ): المرسل هو الأدمن (صور محوّلة من تيليجرام أو مشاركة من واتساب)
  if (isSentByAdmin) {
    if (activeSuppliers.length === 0) {
      await sendTelegramMessage(
        chatId,
        "⚠️ لا يوجد موردون نشطون مسجلون في التطبيق حالياً. أضف أول مورد من شاشة الموردين أولاً."
      ).catch(() => {});
      return;
    }

    // 1. محاولة التعرف التلقائي من مصدر الـ Forward في تيليجرام
    const forwardHints = extractForwardHints(message);
    let chosenSupplier = matchSupplierFromForward(activeSuppliers, forwardHints);
    let autoDetected = false;

    if (chosenSupplier) {
      autoDetected = true;
    } else {
      // 2. استخدام «المورد النشط» المثبّت في جلسة الأدمن (مثالي لصور واتساب المتتالية)
      const session = await getAdminBotSession(db);
      const activeId = (session.activeSupplierId || "").toString().trim();
      if (activeId) {
        chosenSupplier = activeSuppliers.find((s) => s.id === activeId) || null;
      }
    }

    // 3. لو مفيش مورد محدد: نحجز الصورة مؤقتاً ونطلع أزرار الموردين تحتها فوراً
    if (!chosenSupplier) {
      const pendingKey = crypto.randomBytes(4).toString("hex");
      const sessionRef = db
        .collection(ON_DEMAND_COLLECTIONS.settings)
        .doc(TG_ADMIN_SESSION_DOC);

      await sessionRef.set(
        {
          pendingPhotos: {
            [pendingKey]: {
              fileId: payload.fileId,
              fileUniqueId: payload.fileUniqueId,
              fileSize: payload.fileSize,
              rawCaption: payload.rawCaption,
              createdAtMs: Date.now(),
            },
          },
          updatedAt: admin.firestore.Timestamp.now(),
        },
        { merge: true }
      );

      const kb = buildSuppliersKeyboard(activeSuppliers, `od_adm_p:${pendingKey}`);
      await sendTelegramMessage(
        chatId,
        "🏪 <b>الصورة دي تبع أنهي مورد؟</b>\nاختر المورد الآن وسيتم تحليلها فوراً وتثبيته للصور التالية:",
        kb
      ).catch(() => {});
      return;
    }

    await processTelegramPhotoForSupplier({
      db,
      supplier: chosenSupplier,
      fileId: payload.fileId,
      fileUniqueId: payload.fileUniqueId,
      fileSize: payload.fileSize,
      rawCaption: payload.rawCaption,
      replyChatId: chatId,
      adminChatId,
      isSentByAdmin: true,
      autoDetectedSource: autoDetected,
    });
    return;
  }

  // مسار (ب): المرسل هو مورد مسجل مباشرة في النظام
  const matchedSupplier = activeSuppliers.find(
    (s) => (s.telegramChatId || "").toString().trim() === chatId
  );

  if (!matchedSupplier) {
    await sendTelegramMessage(
      chatId,
      "⚠️ هذا الحساب غير مربوط في <b>RAMY STORE</b>.\nأرسل <code>/id</code> للحصول على رقم الربط وأدخله في التطبيق (إعدادات التوريد للأدمن أو ملف المورد)."
    ).catch(() => {});
    return;
  }

  await processTelegramPhotoForSupplier({
    db,
    supplier: matchedSupplier,
    fileId: payload.fileId,
    fileUniqueId: payload.fileUniqueId,
    fileSize: payload.fileSize,
    rawCaption: payload.rawCaption,
    replyChatId: chatId,
    adminChatId,
    isSentByAdmin: false,
    autoDetectedSource: true,
  });
}

async function handleAdminStagingCallback({ db, action, stagingId, config }) {
  const stagingRef = db.collection(ON_DEMAND_COLLECTIONS.staging).doc(stagingId);
  const snap = await stagingRef.get();
  if (!snap.exists) {
    return { message: "العنصر غير موجود في صندوق المراجعة", clearButtons: true };
  }

  const item = snap.data() || {};
  if (item.status !== "pending") {
    return { message: "ℹ️ تم التعامل مع هذا العنصر مسبقاً", clearButtons: true };
  }

  const nowTs = admin.firestore.Timestamp.now();

  if (action === "od_stg_no") {
    const sourceUrl = (item.sourceImageUrl || "").toString().trim();
    if (sourceUrl.includes("on_demand_staging")) {
      try {
        const match = /\/o\/([^?]+)/.exec(sourceUrl);
        if (match && match[1]) {
          await admin.storage().bucket().file(decodeURIComponent(match[1])).delete();
        }
      } catch (_) {}
    }

    await stagingRef.update({
      status: "rejected",
      notes: "تم الرفض والحذف من بوت تيليجرام",
      updatedAt: nowTs,
    });
    return { message: "🗑️ تم رفض العنصر وحذفه من صندوق المراجعة", clearButtons: true };
  }

  const wholesale = Number(item.extractedWholesalePrice || 0);
  if (wholesale <= 0) {
    return {
      message: "⚠️ سعر الجملة غير محدد — راجعه واعتمده من التطبيق",
      clearButtons: false,
    };
  }

  const supSnap = item.supplierId
    ? await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(item.supplierId).get()
    : null;
  const supplier = supSnap && supSnap.exists ? supSnap.data() || {} : {};

  if (action === "od_stg_ok") {
    const selectedName = (item.selectedName || "").toString().trim();
    if (!selectedName) {
      return { message: "⚠️ اسم المنتج فارغ — راجعه من التطبيق", clearButtons: false };
    }

    const apiKey = (process.env.GEMINI_API_KEY || "").trim();
    let description = (item.aiGeneratedDescription || "").toString().trim();
    if (!description && apiKey) {
      description = await generateQuickDescriptionAr(selectedName, apiKey);
    }

    const sellingPrice = odCalculateSelling(
      wholesale,
      config,
      supplier.customProfitPercent ?? null,
      supplier.customMinProfitFloorEgp ?? null
    );

    const images = [];
    if (Array.isArray(item.cleanImages) && item.cleanImages.length > 0) {
      images.push(...item.cleanImages);
    } else if (item.sourceImageUrl) {
      images.push(item.sourceImageUrl);
    }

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
      normalizedMatchKey:
        item.normalizedMatchKey || odNormalizeKey(item.brand, item.modelNumber),
      category: item.suggestedCategory || "Uncategorized",
      subCategory: item.suggestedSubCategory || "Uncategorized",
      imageUrl: images[0] || "",
      images,
      variations: [],
      barcodes: [],
      supplierOffers: [offer],
      manualPriceOverride: null,
      cachedBestSellingPrice: sellingPrice,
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
      matchedExistingProductId: prodRef.id,
      updatedAt: nowTs,
    });

    await batch.commit();
    return {
      message: `✅ تم اعتماد ونشر «${selectedName}» بالكتالوج (${sellingPrice} ج.م)`,
      clearButtons: true,
    };
  }

  if (action === "od_stg_mrg") {
    const targetProductId = (item.matchedExistingProductId || "").toString().trim();
    if (!targetProductId) {
      return { message: "⚠️ المنتج المطابق غير محدد — راجعه من التطبيق", clearButtons: false };
    }

    const prodRef = db.collection(ON_DEMAND_COLLECTIONS.products).doc(targetProductId);
    const txRes = await db.runTransaction(async (tx) => {
      const pSnap = await tx.get(prodRef);
      if (!pSnap.exists) {
        return { ok: false, message: "المنتج الأصلي غير موجود" };
      }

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

      tx.update(prodRef, {
        supplierOffers: offers,
        cachedBestWholesalePrice: odRoundMoney(bestWholesale),
        cachedBestSellingPrice:
          pd.manualPriceOverride && Number(pd.manualPriceOverride) > 0
            ? Number(pd.manualPriceOverride)
            : bestSell,
        cachedBestSupplierId: bestOffer.supplierId || item.supplierId || "",
        cachedBestSupplierName: bestOffer.supplierName || supplier.name || "",
        isFrozen: false,
        lastSyncedAt: nowTs,
        updatedAt: nowTs,
      });

      tx.update(stagingRef, {
        status: "merged",
        updatedAt: nowTs,
      });

      return {
        ok: true,
        message: `🔄 تم الدمج/التحديث في «${pd.name || item.selectedName}» (سعر البيع: ${bestSell} ج.م)`,
      };
    });

    return { message: txRes.message, clearButtons: txRes.ok };
  }

  return { message: "إجراء غير معروف", clearButtons: false };
}

// =======================================================
// 11. [On-Demand] Webhook تفاعلي مؤمّن بالكامل لبوت التليجرام
// =======================================================
exports.onDemandTelegramWebhook = onRequest(
  {
    secrets: ["TELEGRAM_BOT_TOKEN", "TELEGRAM_WEBHOOK_SECRET", "GEMINI_API_KEY"],
    timeoutSeconds: 120,
  },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).send("Method Not Allowed");
      return;
    }

    // 1. التحقق الإجباري من التوقيع السري القادم من خوادم تليجرام فقط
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
      const config = await getOnDemandMainConfig(db);
      const adminChatId = (config.telegramAdminChatId || "").toString().trim();

      // 2. معالجة الرسائل الواردة (أوامر الأدمن + /start و /id + صور الكتالوجات)
      if (update.message && update.message.chat && update.message.chat.id) {
        const msg = update.message;
        const chatId = msg.chat.id.toString();
        const text = (msg.text || "").toString().trim();
        const isAdmin = adminChatId !== "" && chatId === adminChatId;

        if (text.startsWith("/id")) {
          await sendTelegramMessage(
            chatId,
            `🆔 رقم الـ Chat ID الخاص بك هو:\n<code>${escapeHtml(chatId)}</code>`
          ).catch(() => {});
          res.status(200).send("OK");
          return;
        }

        if (text.startsWith("/start")) {
          if (isAdmin) {
            const session = await getAdminBotSession(db);
            const activeSupName = (session.activeSupplierName || "").toString().trim();
            await sendTelegramMessage(
              chatId,
              `👋 أهلاً بك يا باشمهندس في بوت تشغيل <b>RAMY STORE</b>\n` +
                `🏪 المورد النشط حالياً: <b>${escapeHtml(activeSupName || "غير محدد")}</b>\n\n` +
                `• لصور واتساب: اختر المورد النشط مرة واحدة ثم حوّل أي عدد صور.\n` +
                `• لصور تيليجرام: حوّلها مباشرة وسيتعرف البوت على المورد تلقائياً.`,
              {
                inline_keyboard: [
                  [{ text: "🏪 اختيار / تغيير المورد النشط", callback_data: "od_adm_menu" }],
                  [{ text: "❌ إلغاء تثبيت المورد النشط", callback_data: "od_adm_clear" }],
                ],
              }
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

        if (isAdmin && (text.startsWith("/supplier") || text.startsWith("/s"))) {
          const suppliers = await getActiveSuppliersList(db);
          if (suppliers.length === 0) {
            await sendTelegramMessage(chatId, "⚠️ لا يوجد موردون نشطون حالياً.").catch(() => {});
          } else {
            const session = await getAdminBotSession(db);
            const cur = (session.activeSupplierName || "").toString().trim();
            const kb = buildSuppliersKeyboard(suppliers, "od_adm_sup");
            kb.inline_keyboard.push([
              { text: "❌ إلغاء تثبيت المورد", callback_data: "od_adm_clear" },
            ]);
            await sendTelegramMessage(
              chatId,
              `🏪 <b>اختر المورد النشط للصور القادمة:</b>\n${cur ? `الحالي: <b>${escapeHtml(cur)}</b>` : "لا يوجد مورد مثبّت حالياً"}`,
              kb
            ).catch(() => {});
          }
          res.status(200).send("OK");
          return;
        }

        if (isAdmin && text.startsWith("/clear")) {
          await setAdminActiveSupplier(db, null);
          await sendTelegramMessage(
            chatId,
            "✅ تم إلغاء تثبيت المورد النشط. سيسألك البوت عن المورد مع الصورة القادمة."
          ).catch(() => {});
          res.status(200).send("OK");
          return;
        }

        const hasPhoto =
          (Array.isArray(msg.photo) && msg.photo.length > 0) ||
          (msg.document &&
            (msg.document.mime_type || "").toString().startsWith("image/"));

        if (hasPhoto) {
          await handleTelegramCatalogPhoto(db, msg, config);
        }

        res.status(200).send("OK");
        return;
      }

      // 3. معالجة الأزرار التفاعلية (تحديد المورد + اعتماد المسودات + تأكيد الأوردرات)
      const cb = update.callback_query;
      if (!cb || !cb.data) {
        res.status(200).send("OK");
        return;
      }

      const dataStr = cb.data.toString();
      const parts = dataStr.split(":");
      const action = parts[0] || "";
      const senderChatId = (cb.message?.chat?.id ?? cb.from?.id ?? "").toString().trim();
      const isAdmin = adminChatId !== "" && senderChatId === adminChatId;

      let answerText = "طلب غير صالح";
      let shouldRemoveKeyboard = false;
      let suppressFooterMessage = false;

      // أزرار الأدمن لإدارة المورد النشط واعتماد المسودات
      if (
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
            kb.inline_keyboard.push([
              { text: "❌ إلغاء تثبيت المورد", callback_data: "od_adm_clear" },
            ]);
            await sendTelegramMessage(
              senderChatId,
              "🏪 <b>اختر المورد النشط للصور القادمة:</b>",
              kb
            ).catch(() => {});
            answerText = "تم عرض قائمة الموردين";
            suppressFooterMessage = true;
          }
        } else if (action === "od_adm_clear") {
          await setAdminActiveSupplier(db, null);
          answerText = "تم إلغاء تثبيت المورد النشط";
          shouldRemoveKeyboard = true;
        } else if (action === "od_adm_sup") {
          const pickedSupId = (parts[1] || "").trim();
          const suppliers = await getActiveSuppliersList(db);
          const picked = suppliers.find((s) => s.id === pickedSupId);
          if (!picked) {
            answerText = "المورد غير موجود أو موقوف";
          } else {
            await setAdminActiveSupplier(db, picked);
            answerText = `✅ المورد النشط الآن: ${picked.name} — ابعت الصور الآن`;
            shouldRemoveKeyboard = true;
          }
        } else if (action === "od_adm_p") {
          const pendingKey = (parts[1] || "").trim();
          const pickedSupId = (parts[2] || "").trim();
          const suppliers = await getActiveSuppliersList(db);
          const picked = suppliers.find((s) => s.id === pickedSupId);
          const session = await getAdminBotSession(db);
          const pendingPhoto = session.pendingPhotos?.[pendingKey];

          if (!picked || !pendingPhoto) {
            answerText = "انتهت صلاحية الصورة المعلّقة، أعد إرسالها بعد اختيار المورد";
            shouldRemoveKeyboard = true;
          } else {
            await setAdminActiveSupplier(db, picked);
            await db
              .collection(ON_DEMAND_COLLECTIONS.settings)
              .doc(TG_ADMIN_SESSION_DOC)
              .update({
                [`pendingPhotos.${pendingKey}`]: admin.firestore.FieldValue.delete(),
              })
              .catch(() => {});

            if (cb.message?.chat?.id && cb.message?.message_id) {
              await clearTelegramInlineKeyboard(cb.message.chat.id, cb.message.message_id);
            }
            if (token && cb.id) {
              await axios
                .post(
                  `https://api.telegram.org/bot${token}/answerCallbackQuery`,
                  {
                    callback_query_id: cb.id,
                    text: `⏳ جاري تحليل الصورة للمورد ${picked.name}...`,
                  },
                  { timeout: 10000 }
                )
                .catch(() => {});
            }

            await processTelegramPhotoForSupplier({
              db,
              supplier: picked,
              fileId: pendingPhoto.fileId,
              fileUniqueId: pendingPhoto.fileUniqueId,
              fileSize: Number(pendingPhoto.fileSize || 0),
              rawCaption: (pendingPhoto.rawCaption || "").toString(),
              replyChatId: senderChatId,
              adminChatId,
              isSentByAdmin: true,
              autoDetectedSource: false,
            });
            res.status(200).send("OK");
            return;
          }
        }
      } else if (action === "od_stg_ok" || action === "od_stg_mrg" || action === "od_stg_no") {
        if (!isAdmin) {
          answerText = "⛔ غير مصرح لك بهذا الإجراء";
        } else {
          const stagingId = (parts[1] || "").trim();
          const stgRes = await handleAdminStagingCallback({
            db,
            action,
            stagingId,
            config,
          });
          answerText = stgRes.message;
          shouldRemoveKeyboard = stgRes.clearButtons;
        }
      } else {
        // أزرار الأوردرات الحالية (تأكيد المورد / اعتذار المورد / استلام المندوب)
        const orderId = (parts[1] || "").trim();
        const supplierId = (parts[2] || "").trim();

        if (orderId && senderChatId) {
          const orderRef = db.collection(ON_DEMAND_COLLECTIONS.orders).doc(orderId);

          const txResult = await db.runTransaction(async (tx) => {
            const orderSnap = await tx.get(orderRef);
            if (!orderSnap.exists) {
              return { message: "الأوردر غير موجود", clearButtons: true };
            }

            const order = orderSnap.data() || {};
            const code = order.orderNumber ? `OD-${order.orderNumber}` : orderId.slice(0, 8);
            const nowTs = admin.firestore.Timestamp.now();

            if (action === "od_sup_ok" || action === "od_sup_no") {
              if (!supplierId || order.activeSupplierId !== supplierId) {
                return { message: "هذا الطلب لم يعد مسنداً لهذا المورد", clearButtons: true };
              }

              const supRef = db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(supplierId);
              const supSnap = await tx.get(supRef);
              if (!supSnap.exists) {
                return { message: "حساب المورد غير موجود", clearButtons: false };
              }

              const registeredChatId = (supSnap.data()?.telegramChatId || "").toString().trim();
              if (!registeredChatId || registeredChatId !== senderChatId) {
                return { message: "⛔ غير مصرح لك بالرد على هذا الطلب", clearButtons: false };
              }

              // صمام منع تكرار العملية ومضاعفة رصيد المورد (Idempotency Guard)
              const allowedStatuses = ["pending", "awaitingSupplier", "escalatedToBackup"];
              if (!allowedStatuses.includes(order.status)) {
                return {
                  message: `ℹ️ تم تسجيل رد سابق للطلب ${code} بالفعل`,
                  clearButtons: true,
                };
              }

              if (action === "od_sup_ok") {
                const nextStatus = order.assignedRunnerId
                  ? "runnerAssigned"
                  : "supplierConfirmed";
                const wholesaleAmount = odRoundMoney(order.totalWholesaleCost || 0);

                tx.update(orderRef, {
                  status: nextStatus,
                  slaExpiresAt: null,
                  supplierConfirmedAt: nowTs,
                  updatedAt: nowTs,
                });

                tx.update(supRef, {
                  totalOrdersConfirmed: admin.firestore.FieldValue.increment(1),
                  pendingBalance: admin.firestore.FieldValue.increment(wholesaleAmount),
                  updatedAt: nowTs,
                });

                return { message: `✅ تم تأكيد حجز ${code}`, clearButtons: true };
              } else {
                tx.update(orderRef, {
                  status: "rescueNeeded",
                  slaExpiresAt: null,
                  updatedAt: nowTs,
                });

                tx.update(supRef, {
                  totalOrdersRejected: admin.firestore.FieldValue.increment(1),
                  updatedAt: nowTs,
                });

                return { message: `تم تسجيل اعتذار المورد لـ ${code}`, clearButtons: true };
              }
            }

            if (action === "od_run_pickup") {
              const runnerId = (order.assignedRunnerId || "").toString().trim();
              if (!runnerId) {
                return { message: "لا يوجد مندوب مسند لهذا الطلب", clearButtons: true };
              }

              const runRef = db.collection(ON_DEMAND_COLLECTIONS.runners).doc(runnerId);
              const runSnap = await tx.get(runRef);
              if (!runSnap.exists) {
                return { message: "حساب المندوب غير موجود", clearButtons: false };
              }

              const registeredChatId = (runSnap.data()?.telegramChatId || "").toString().trim();
              if (!registeredChatId || registeredChatId !== senderChatId) {
                return { message: "⛔ غير مصرح لك بتحديث هذا الطلب", clearButtons: false };
              }

              const allowedPickupStatuses = ["runnerAssigned", "supplierConfirmed"];
              if (!allowedPickupStatuses.includes(order.status)) {
                return {
                  message: `ℹ️ تم تسجيل استلام ${code} مسبقاً أو تغيّرت حالته`,
                  clearButtons: true,
                };
              }

              tx.update(orderRef, {
                status: "pickedUpFromSupplier",
                pickedUpAt: nowTs,
                updatedAt: nowTs,
              });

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

        if (shouldRemoveKeyboard && cb.message?.chat?.id && cb.message?.message_id) {
          await clearTelegramInlineKeyboard(cb.message.chat.id, cb.message.message_id);
        }

        if (!suppressFooterMessage && cb.message?.chat?.id) {
          await sendTelegramMessage(
            cb.message.chat.id,
            `✔️ <b>${escapeHtml(answerText)}</b>`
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

  // حماية SSRF: قبول روابط docs.google.com/spreadsheets/d/... فقط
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

    // 1. فحص الأوردرات التي تجاوزت مهلة رد المورد (SLA)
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

      // جلب المورد البديل المقترح قبل فتح الـ Transaction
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

      // تنفيذ التحديث داخل Transaction لمنع التصادم مع رد المورد اللحظي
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

          // صمام أمان الهامش: إيقاف التصعيد التلقائي إذا انخفض الربح عن الحد الأدنى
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

    // 2. فحص الصلاحية المتدرجة (TTL) للمنتجات النشطة غير المجمدة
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