const { onCall, onRequest, HttpsError } = require("firebase-functions/v2/https");
const { onDocumentUpdated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const admin = require('firebase-admin');
const axios = require('axios');

admin.initializeApp();

const ON_DEMAND_COLLECTIONS = {
  settings: 'on_demand_settings',
  mainConfigDoc: 'main_config',
  suppliers: 'on_demand_suppliers',
  runners: 'on_demand_runners',
  products: 'on_demand_products',
  staging: 'on_demand_staging',
  orders: 'on_demand_orders',
  ledger: 'on_demand_ledger',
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
`;

function odRoundMoney(val) {
  const n = Number(val);
  if (!Number.isFinite(n)) return 0;
  return Math.round(n * 100) / 100;
}

function odNormalizeKey(brand, model) {
  return `${(brand || '').toString().trim().toLowerCase()}|${(model || '').toString().trim().toLowerCase()}`
    .replace(/[^a-z0-9\u0600-\u06ff|]+/g, '')
    .trim();
}

function odComputeHash(input) {
  const norm = (input || '').toString().trim().toLowerCase().replace(/\s+/g, ' ');
  let h1 = 0x811c9dc5;
  let h2 = 0x9e3779b1;
  for (let i = 0; i < norm.length; i++) {
    const code = norm.charCodeAt(i);
    h1 ^= code;
    h1 = Math.imul(h1, 0x01000193) >>> 0;
    h2 ^= (code + i);
    h2 = Math.imul(h2, 0x85ebca6b) >>> 0;
  }
  return `${h1.toString(16).padStart(8, '0')}${h2.toString(16).padStart(8, '0')}`;
}

function odCalculateSelling(wholesale, config) {
  const w = Number(wholesale || 0);
  if (w <= 0) return 0;
  const tiers = Array.isArray(config?.pricingTiers) && config.pricingTiers.length > 0
    ? [...config.pricingTiers].sort((a, b) => Number(a.minWholesale || 0) - Number(b.minWholesale || 0))
    : [
        { minWholesale: 0, maxWholesale: 500, profitPercent: 20, minProfitFloorEgp: 50, roundingStepEgp: 5 },
        { minWholesale: 500, maxWholesale: 2500, profitPercent: 14, minProfitFloorEgp: 80, roundingStepEgp: 5 },
        { minWholesale: 2500, maxWholesale: null, profitPercent: 10, minProfitFloorEgp: 150, roundingStepEgp: 10 },
      ];

  let chosen = tiers[tiers.length - 1];
  for (const t of tiers) {
    const minW = Number(t.minWholesale || 0);
    const maxW = (t.maxWholesale === null || t.maxWholesale === undefined) ? Infinity : Number(t.maxWholesale);
    if (w >= minW && w <= maxW) {
      chosen = t;
      break;
    }
  }

  const pctProfit = w * (Number(chosen.profitPercent || 12) / 100);
  const profit = Math.max(pctProfit, Number(chosen.minProfitFloorEgp || 50));
  const rawSell = w + profit;
  const step = Number(chosen.roundingStepEgp || 5);
  if (step > 0) {
    return odRoundMoney(Math.ceil(rawSell / step) * step);
  }
  return odRoundMoney(rawSell);
}

function getTelegramToken() {
  return (process.env.TELEGRAM_BOT_TOKEN || '').trim();
}

async function sendTelegramMessage(chatId, text, replyMarkup = null) {
  const token = getTelegramToken();
  if (!token || !chatId) return false;
  const payload = {
    chat_id: chatId.toString().trim(),
    text,
    parse_mode: 'HTML',
  };
  if (replyMarkup) payload.reply_markup = replyMarkup;
  await axios.post(`https://api.telegram.org/bot${token}/sendMessage`, payload, {
    timeout: 15000,
  });
  return true;
}

// =======================================================
// مساعد داخلي: تغليف صوت PCM الخام بهيدر WAV جاهز للتشغيل على أندرويد
// =======================================================
function ensureWavBuffer(rawBuffer, mimeType = '') {
  if (rawBuffer.length >= 4 && rawBuffer.slice(0, 4).toString('ascii') === 'RIFF') {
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
  header.write('RIFF', 0);
  header.writeUInt32LE(36 + dataSize, 4);
  header.write('WAVE', 8);
  header.write('fmt ', 12);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(numChannels, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(byteRate, 28);
  header.writeUInt16LE(blockAlign, 32);
  header.writeUInt16LE(bitsPerSample, 34);
  header.write('data', 36);
  header.writeUInt32LE(dataSize, 40);

  return Buffer.concat([header, rawBuffer]);
}

// =======================================================
// 1. دالة المساعد الذكي (ناصح: مبيعات + دعم فني + خدمة عملاء بالعامية المصرية)
// =======================================================
exports.askNaaseh = onCall(
  { secrets: ["GEMINI_API_KEY"] },
  async (request) => {
    const userPrompt = request.data?.prompt;
    if (!userPrompt) {
      throw new HttpsError("invalid-argument", "برجاء إدخال السؤال");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';

    try {
      const db = admin.firestore();

      // سحب كل المنتجات + إعدادات ناصح + الكاش باك + طرق الدفع بالتوازي
      const [productSnap, naasehDoc, loyaltyDoc, paymentDoc] = await Promise.all([
        db.collection('products').get(),
        db.collection('settings').doc('naaseh_settings').get(),
        db.collection('settings').doc('loyalty_settings').get(),
        db.collection('settings').doc('payment_methods').get(),
      ]);

      // بناء الكتالوج الكامل لجميع المنتجات النشطة في المتجر
      const catalogLines = [];
      for (const doc of productSnap.docs) {
        const d = doc.data() || {};
        if (d.isActive === false) continue;

        const name = (d.name || d.title || '').toString().trim();
        if (!name) continue;

        const price = Number(d.price || 0);
        const oldPrice = Number(d.oldPrice || 0);
        const category = (d.category || '').toString().trim();
        const subCategory = (d.subCategory || '').toString().trim();
        const warranty = (d.warranty || '').toString().trim();

        let stock = Number(d.stockQuantity || 0);
        if (Array.isArray(d.batches) && d.batches.length > 0) {
          stock = d.batches.reduce((sum, b) => sum + Number(b?.quantity || 0), 0);
        }
        const isAvailable = (d.inStock === true) || stock > 0;

        let line = `- ${name} | السعر: ${price} ج.م`;
        if (oldPrice > price) line += ` (بدل ${oldPrice} ج.م)`;
        if (category) line += ` | القسم: ${category}${subCategory && subCategory !== 'Uncategorized' ? ' - ' + subCategory : ''}`;
        line += ` | التوفر: ${isAvailable ? `متاح (${stock > 0 ? stock + ' قطعة' : 'متوفر'})` : 'خلصان حالياً'}`;
        if (warranty) line += ` | الضمان: ${warranty}`;
        catalogLines.push(line);
      }

      const catalogContext = catalogLines.length > 0
        ? catalogLines.join('\n')
        : 'لا توجد منتجات نشطة مسجلة حالياً.';

      // سياسات المتجر الحية من لوحة الأدمن (settings/naaseh_settings)
      const nData = naasehDoc.exists ? (naasehDoc.data() || {}) : {};
      const returnPolicy = (nData.returnPolicy || 'الاسترجاع والاستبدال متاح خلال 14 يوم من تاريخ الاستلام، بشرط المنتج يكون بحالته الأصلية ومعاه الكرتونة وكامل مشتملاته.').toString().trim();
      const warrantyPolicy = (nData.warrantyPolicy || 'الضمان بيختلف حسب نوع المنتج: فيه منتجات بضمان الوكيل، ومنتجات بضمان المتجر، ومنتجات بضمان تشغيل لعدد أيام محدد، وبعض الإكسسوارات بدون ضمان.').toString().trim();
      const shippingDuration = (nData.shippingDuration || 'مدة الشحن من يومين لـ 3 أيام عمل لكل المحافظات.').toString().trim();
      const freeShippingPolicy = (nData.freeShippingPolicy || 'تقدر تتابع عروض الشحن المجاني المتاحة مباشرة في سلة المشتريات وقت إتمام الطلب.').toString().trim();
      const paymentPolicy = (nData.paymentPolicy || 'متاح الدفع عند الاستلام، والدفع الإلكتروني بالفيزا والبطاقات البنكية، والمحافظ الإلكترونية، وإنستا باي.').toString().trim();
      const contactInfo = (nData.contactInfo || '').toString().trim();
      const extraFaq = (nData.extraFaq || '').toString().trim();

      // قراءة بيانات الكاش باك الحية (settings/loyalty_settings)
      let loyaltyContext = 'نظام الكاش باك غير مفعل حالياً.';
      if (loyaltyDoc.exists) {
        const l = loyaltyDoc.data() || {};
        if (l.isCashbackEnabled === true) {
          loyaltyContext = `نظام كاش باك الأمانة شغال بنسبة ${l.cashbackPercentage ?? 3}% على الطلبات، بحد أدنى للطلب ${l.minOrderForCashback ?? 500} ج.م، وبحد أقصى ${l.maxCashbackPerOrder ?? 150} ج.م للطلب الواحد، وبينزل في رصيد العميل تلقائياً بعد تسليم الطلب.`;
        }
      }

      // قراءة المحفظة وبنك إنستا باي النشطين (settings/payment_methods)
      let activeDigitalPayment = '';
      if (paymentDoc.exists) {
        const p = paymentDoc.data() || {};
        const walletMap = { orange: 'أورنج كاش', vodafone: 'فودافون كاش', etisalat: 'اتصالات كاش' };
        const bankMap = { nbk: 'بنك الكويت الوطني NBK', ahly: 'البنك الأهلي المصري' };
        const walletName = walletMap[p.selectedWallet] || '';
        const bankName = bankMap[p.selectedInstaPayBank] || '';
        const parts = [];
        if (walletName) parts.push(`المحفظة الإلكترونية النشطة حالياً: ${walletName}`);
        if (bankName) parts.push(`وحساب إنستا باي النشط: ${bankName}`);
        if (parts.length > 0) activeDigitalPayment = parts.join('، ') + ' (وبيانات التحويل والـ QR بتظهر تلقائياً في صفحة الدفع).';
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
${contactInfo ? `- بيانات التواصل مع إدارة المتجر: ${contactInfo}` : ''}
${extraFaq ? `- معلومات وتعليمات إضافية من إدارة المتجر:\n${extraFaq}` : ''}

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
  - لو العميل طلب تعديل أو إلغاء طلب قائم أو متابعة شحنة بعينها، وجّهه بلطف يتابع حالة الطلب من قسم "سجل الطلبات" جوه التطبيق أو يتواصل مع إدارة المتجر${contactInfo ? ` (${contactInfo})` : ''}.
      `;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        {
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents: [{ parts: [{ text: userPrompt }] }]
        },
        {
          headers: { 'Content-Type': 'application/json' }
        }
      );

      const replyText = res.data.candidates?.[0]?.content?.parts?.[0]?.text || "معلش يا فندم، حصلت مشكلة بسيطة ومقدرتش أجهز الرد دلوقتي، جرب تسألني تاني.";
      return { reply: replyText };

    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("Gemini Real Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 1B. دالة تحويل ردود ناصح لصوت شاب طبيعي عبر Gemini TTS مع نبرة وأداء واضح
// =======================================================
const NAASEH_VOICE_STYLES = {
  Charon: "Calm, warm, polite Egyptian Arabic customer service tone, natural moderate pace",
  Puck: "Upbeat, energetic, cheerful young Egyptian man with a vocal smile, lively fast-paced delivery",
  Orus: "Confident, firm, authoritative senior tech advisor, clear and measured cadence",
  Algenib: "Deep, gravelly, mature and serious resonant tone, slow and deliberate pace",
  Enceladus: "Soft, gentle, relaxed and friendly conversational tone, unhurried soothing pace",
  Fenrir: "Dynamic, enthusiastic, expressive and passionate tone",
  Alnilam: "Crisp, articulate, clear professional announcer style"
};

exports.synthesizeNaasehSpeech = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 60 },
  async (request) => {
    const rawText = (request.data?.text || '').toString().trim();
    const voiceOverride = (request.data?.voiceOverride || '').toString().trim();

    if (!rawText) {
      throw new HttpsError("invalid-argument", "النص المطلوب نطقه فارغ");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    const cleanText = rawText
      .replace(/ج\.م/g, ' جنيه مصري ')
      .replace(/[*#_`~|]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim()
      .slice(0, 1500);

    try {
      let voiceName = voiceOverride;
      if (!voiceName) {
        const settingsDoc = await admin.firestore().collection('settings').doc('naaseh_settings').get();
        voiceName = (settingsDoc.exists && settingsDoc.data()?.voiceName)
          ? settingsDoc.data().voiceName.toString().trim()
          : 'Charon';
      }

      const voiceStyle = NAASEH_VOICE_STYLES[voiceName] || NAASEH_VOICE_STYLES.Charon;
      const ttsUrl = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.8-flash-lite-tts:generateContent?key=${apiKey}`;

      const callTts = async (voiceConfigObj, includeStyle) => {
        const textPart = includeStyle
          ? { text: cleanText, speechMetadata: { style: voiceStyle } }
          : { text: cleanText };

        return axios.post(
          ttsUrl,
          {
            contents: [
              {
                role: "user",
                parts: [textPart]
              }
            ],
            generationConfig: {
              responseModalities: ["AUDIO"],
              speechConfig: {
                voiceConfig: voiceConfigObj
              }
            }
          },
          {
            headers: { 'Content-Type': 'application/json' },
            timeout: 45000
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
      const audioPart = parts.find(p => p.inlineData && p.inlineData.data);

      if (!audioPart) {
        throw new HttpsError("internal", "لم يتم استلام بيانات صوتية من Gemini TTS");
      }

      const rawBuffer = Buffer.from(audioPart.inlineData.data, 'base64');
      const wavBuffer = ensureWavBuffer(rawBuffer, audioPart.inlineData.mimeType || '');

      return {
        audioBase64: wavBuffer.toString('base64'),
        mimeType: 'audio/wav',
        usedVoice: voiceName
      };
    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("Gemini TTS Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 2. دالة إرسال إشعار تلقائي للعميل عند تغير حالة الطلب
// =======================================================
exports.sendOrderUpdateNotification = onDocumentUpdated("orders/{orderId}", async (event) => {
    const newValue = event.data.after.data();
    const previousValue = event.data.before.data();

    if (newValue.status === previousValue.status) {
      return null;
    }

    const userId = newValue.userId || previousValue.userId;
    const newStatus = newValue.status;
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

      let bodyMsg = `تم تحديث حالة طلبك إلى: ${newStatus}`;
      if (newStatus.toLowerCase() === 'processing') bodyMsg = 'طلبك قيد التجهيز الآن 📦';
      if (newStatus.toLowerCase() === 'shipped') bodyMsg = 'مندوبنا في الطريق إليك 🚚';
      if (newStatus.toLowerCase() === 'delivered') bodyMsg = 'شكراً لتسوقك من رامي ستور! نأمل أن يعجبك المنتج ✅';
      if (newStatus.toLowerCase() === 'cancelled') bodyMsg = 'تم إلغاء طلبك، وإرجاع المبالغ لحسابك ❌';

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
      console.error("❌ فشل إرسال الإشعار:", error);
      return null;
    }
});

// =======================================================
// 3. دالة الدفع الآمن عبر Paymob
// =======================================================
exports.createSecurePaymobOrder = onCall(
  { secrets: ["PAYMOB_API_KEY"] },
  async (request) => {
    const data = request.data;

    const totalAmount = data.totalAmount || 0;
    const amountCents = Math.round(totalAmount * 100).toString();

    const apiKey = process.env.PAYMOB_API_KEY ? process.env.PAYMOB_API_KEY.trim() : '';
    const integrationId = data.isLive ? "LIVE_INTEGRATION_ID" : "5911923";

    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الدفع غير متوفر على السيرفر");
    }

    try {
      const authRes = await axios.post("https://accept.paymob.com/api/auth/tokens", { api_key: apiKey });
      const token = authRes.data.token;

      const orderRes = await axios.post("https://accept.paymob.com/api/ecommerce/orders", {
              auth_token: token,
              delivery_needed: "false",
              amount_cents: amountCents,
              currency: "EGP",
              items: []
            });

      const paymentKeyRes = await axios.post("https://accept.paymob.com/api/acceptance/payment_keys", {
        auth_token: token,
        amount_cents: amountCents,
        expiration: 3600,
        order_id: orderRes.data.id,
        billing_data: data.billingData,
        currency: "EGP",
        integration_id: integrationId
      });

      return { paymentToken: paymentKeyRes.data.token };
    } catch (error) {
      console.error("Paymob Error:", error.response?.data || error.message);
      throw new HttpsError("internal", "فشل إعداد الدفع عبر بوابة بيموب");
    }
  }
);

// =======================================================
// 4. دالة تحليل الفواتير بالذكاء الاصطناعي (AI Invoice Parser)
// =======================================================
exports.analyzeInvoice = onCall(
  { secrets: ["GEMINI_API_KEY"] },
  async (request) => {
    const base64Image = request.data?.imageBase64;
    if (!base64Image) {
      throw new HttpsError("invalid-argument", "برجاء إرسال صورة الفاتورة");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';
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
          systemInstruction: {
            parts: [{ text: systemInstruction }]
          },
          contents: [
            {
              parts: [
                { text: "Extract invoice details from this image accurately and return only JSON." },
                {
                  inlineData: {
                    mimeType: "image/jpeg",
                    data: base64Image
                  }
                }
              ]
            }
          ]
        },
        {
          headers: { 'Content-Type': 'application/json' }
        }
      );

      const responseText = res.data.candidates?.[0]?.content?.parts?.[0]?.text;
      if (!responseText) {
        throw new HttpsError("internal", "لم يتم استلام رد صالح من نموذج الذكاء الاصطناعي");
      }

      let cleanedJson = responseText.replace(/```(?:json)?/g, "").replace(/```/g, "").trim();
      const parsedData = JSON.parse(cleanedJson);

      return parsedData;

    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("AI Invoice Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 5. دالة جلب صور المنتجات الرسمية من محرك بحث جوجل (عبر Serper)
// =======================================================
exports.searchGoogleImages = onCall({
    secrets: ["SERPER_API_KEY"]
}, async (request) => {
    try {
        const query = request.data.query || request.data.productName || request.data;

        if (!query || typeof query !== 'string') {
            throw new Error("Missing query parameter");
        }

        const apiKey = process.env.SERPER_API_KEY;

        const response = await axios.post(
            'https://google.serper.dev/images',
            {
                q: query,
                gl: "eg",
                hl: "ar"
            },
            {
                headers: {
                    'X-API-KEY': apiKey,
                    'Content-Type': 'application/json'
                }
            }
        );

        if (response.data && response.data.images && response.data.images.length > 0) {
            const images = response.data.images.slice(0, 5).map(img => ({
                link: img.imageUrl,
                title: img.title
            }));
            return { images };
        } else {
            return { images: [] };
        }

    } catch (error) {
        console.error("Image Search API Error:", error.message);
        throw new Error("فشل في جلب الصور من الخادم البديل");
    }
});

// =======================================================
// 6. دالة توليد وصف المنتج بالذكاء الاصطناعي (مفصولة ومنفردة في الجذر تماماً)
// =======================================================
exports.generateProductDescription = onCall(
  { secrets: ["GEMINI_API_KEY"] },
  async (request) => {
    const productName = request.data?.productName;
    const customPrompt = request.data?.prompt;

    if (!productName) {
      throw new HttpsError("invalid-argument", "برجاء إدخال اسم المنتج");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      const promptText = customPrompt || `اكتب وصف تسويقي احترافي وجذاب باللغة العربية لمنتج اسمه "${productName}". الوصف يكون في حدود 3 سطور، يبرز مميزات المنتج ويقنع العميل بالشراء، بدون ذكر أي أسعار أو أسماء موردين أو أرقام فواتير.`;

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;

      const res = await axios.post(
        url,
        {
          contents: [{ parts: [{ text: promptText }] }]
        },
        {
          headers: { 'Content-Type': 'application/json' }
        }
      );

      const descriptionText = res.data.candidates?.[0]?.content?.parts?.[0]?.text || "";
      return { description: descriptionText.trim() };

    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("AI Description Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 7. دالة إرسال إشعار للعملاء بوجود تحديث جديد للتطبيق
// =======================================================
exports.sendAppUpdateNotification = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "يجب تسجيل الدخول أولاً.");
  }

  const title = request.data?.title || "تحديث جديد متاح لتطبيق RAMY STORE 🚀";
  const body = request.data?.body || "افتح التطبيق الآن لتحميل أحدث إصدار.";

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
    console.error("❌ فشل إرسال إشعار التحديث:", error);
    throw new HttpsError("internal", "فشل إرسال إشعار التحديث للعملاء.");
  }
});

// =======================================================
// 8. [On-Demand] تحليل صورة كتالوج المورد بالـ Vision AI (3 اقتراحات اسم + جملة + قسم)
// =======================================================
exports.analyzeOnDemandCatalogImage = onCall(
  { secrets: ["GEMINI_API_KEY"], timeoutSeconds: 60 },
  async (request) => {
    const base64Image = (request.data?.imageBase64 || '').toString().trim();
    const rawCaption = (request.data?.rawCaption || '').toString().trim();
    const supplierName = (request.data?.supplierName || '').toString().trim();

    if (!base64Image) {
      throw new HttpsError("invalid-argument", "برجاء إرسال صورة الكتالوج");
    }

    const apiKey = process.env.GEMINI_API_KEY ? process.env.GEMINI_API_KEY.trim() : '';
    if (!apiKey) {
      throw new HttpsError("failed-precondition", "مفتاح الذكاء الاصطناعي غير متوفر على السيرفر");
    }

    try {
      const systemInstruction = `
You are an expert e-commerce catalog parser for RAMY STORE (computer hardware, laptops, electronics, mobile accessories, networking).
Analyze the supplier catalog photo and caption carefully.
Extract:
- 3 concise, clear product name suggestions in "nameSuggestions" (first suggestion best overall).
- "nameAr" and "nameEn".
- "brand" and "modelNumber" if visible.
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

      const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-3.6-flash:generateContent?key=${apiKey}`;
      const res = await axios.post(
        url,
        {
          systemInstruction: { parts: [{ text: systemInstruction }] },
          contents: [
            {
              parts: [
                {
                  text: `Supplier: ${supplierName || 'Unknown'}. Caption: ${rawCaption || 'None'}. Extract structured product data as JSON only.`,
                },
                {
                  inlineData: {
                    mimeType: "image/jpeg",
                    data: base64Image,
                  },
                },
              ],
            },
          ],
        },
        { headers: { 'Content-Type': 'application/json' }, timeout: 45000 }
      );

      const text = res.data?.candidates?.[0]?.content?.parts?.[0]?.text || '';
      const cleaned = text.replace(/```(?:json)?/g, "").replace(/```/g, "").trim();
      return JSON.parse(cleaned);
    } catch (e) {
      const errorMsg = e.response?.data?.error?.message || e.message;
      console.error("OnDemand Vision Error:", errorMsg);
      throw new HttpsError("internal", errorMsg);
    }
  }
);

// =======================================================
// 9. [On-Demand] إرسال طلب الحجز لبوت تليجرام المورد (Cloud Secret)
// =======================================================
exports.dispatchOnDemandSupplierBot = onCall(
  { secrets: ["TELEGRAM_BOT_TOKEN"] },
  async (request) => {
    const orderId = (request.data?.orderId || '').toString().trim();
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
    const supplierId = (order.activeSupplierId || '').toString().trim();
    if (!supplierId) return { sent: false, reason: 'no_supplier' };

    const supSnap = await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(supplierId).get();
    if (!supSnap.exists) return { sent: false, reason: 'supplier_not_found' };

    const supplier = supSnap.data() || {};
    const chatId = (supplier.telegramChatId || '').toString().trim();
    if (!chatId) return { sent: false, reason: 'no_telegram_chat_id' };

    const code = order.orderNumber ? `OD-${order.orderNumber}` : orderId.slice(0, 8);
    const items = Array.isArray(order.items) ? order.items : [];
    const itemLines = items
      .map((i) => `• <b>${i.productName || 'منتج'}</b> — الكمية: <b>${i.quantity || 1}</b> — الجملة: <b>${i.unitWholesaleCost || 0}</b> ج.م`)
      .join('\n');

    const msg =
      `📦 <b>طلب حجز بضاعة — RAMY STORE</b>\n` +
      `كود الأوردر: <b>${code}</b>\n` +
      `المورد: ${supplier.name || ''}\n` +
      `-----------------\n` +
      `${itemLines}\n` +
      `-----------------\n` +
      `إجمالي الجملة: <b>${order.totalWholesaleCost || 0}</b> ج.م\n` +
      `يرجى تأكيد التوفر أو الاعتذار خلال المهلة المحددة:`;

    const keyboard = {
      inline_keyboard: [
        [
          { text: '✅ متاح ومحجوز', callback_data: `od_sup_ok:${orderId}:${supplierId}` },
          { text: '❌ غير متاح / بديل', callback_data: `od_sup_no:${orderId}:${supplierId}` },
        ],
      ],
    };

    const sent = await sendTelegramMessage(chatId, msg, keyboard);
    if (sent && order.status === 'pending') {
      await orderRef.update({
        status: 'awaitingSupplier',
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }

    return { sent };
  }
);

// =======================================================
// 10. [On-Demand] إرسال مهمة التجميع والاستلام لبوت تليجرام المندوب (Cloud Secret)
// =======================================================
exports.dispatchOnDemandRunnerBot = onCall(
  { secrets: ["TELEGRAM_BOT_TOKEN"] },
  async (request) => {
    const orderId = (request.data?.orderId || '').toString().trim();
    if (!orderId) {
      throw new HttpsError("invalid-argument", "orderId مطلوب");
    }

    const db = admin.firestore();
    const orderSnap = await db.collection(ON_DEMAND_COLLECTIONS.orders).doc(orderId).get();
    if (!orderSnap.exists) {
      throw new HttpsError("not-found", "الأوردر غير موجود");
    }

    const order = orderSnap.data() || {};
    const runnerId = (order.assignedRunnerId || '').toString().trim();
    if (!runnerId) return { sent: false, reason: 'no_runner' };

    const runSnap = await db.collection(ON_DEMAND_COLLECTIONS.runners).doc(runnerId).get();
    if (!runSnap.exists) return { sent: false, reason: 'runner_not_found' };

    const runner = runSnap.data() || {};
    const chatId = (runner.telegramChatId || '').toString().trim();
    if (!chatId) return { sent: false, reason: 'no_telegram_chat_id' };

    const code = order.orderNumber ? `OD-${order.orderNumber}` : orderId.slice(0, 8);
    const items = Array.isArray(order.items) ? order.items : [];
    const itemLines = items
      .map((i) => `• <b>${i.productName || 'منتج'}</b> × <b>${i.quantity || 1}</b>`)
      .join('\n');

    const msg =
      `🚚 <b>مهمة استلام وتغليف — RAMY STORE</b>\n` +
      `كود الأوردر: <b>${code}</b>\n` +
      `المورد: <b>${order.activeSupplierName || ''}</b>\n` +
      `${itemLines}\n` +
      `قيمة الجملة: <b>${order.totalWholesaleCost || 0}</b> ج.م\n` +
      `أجر المشوار: <b>${order.runnerExpense || runner.defaultTaskFeeEgp || 0}</b> ج.م\n` +
      `⚠️ <i>تذكير: تصوير المنتج والتغليف مع البوليصة إجباري قبل الشحن.</i>`;

    const keyboard = {
      inline_keyboard: [
        [
          { text: '📥 تم الاستلام من المورد', callback_data: `od_run_pickup:${orderId}` },
        ],
      ],
    };

    const sent = await sendTelegramMessage(chatId, msg, keyboard);
    return { sent };
  }
);

// =======================================================
// 11. [On-Demand] Webhook تفاعلي لبوت التليجرام (تأكيد / اعتذار / استلام / /start)
// =======================================================
exports.onDemandTelegramWebhook = onRequest(
  { secrets: ["TELEGRAM_BOT_TOKEN"] },
  async (req, res) => {
    try {
      const token = getTelegramToken();
      const update = req.body || {};

      // رد تلقائي على /start أو /id لإظهار Chat ID للمورد أو المندوب بسهولة
      if (update.message && update.message.chat && update.message.chat.id) {
        const text = (update.message.text || '').toString().trim();
        if (text.startsWith('/start') || text.startsWith('/id')) {
          const chatId = update.message.chat.id;
          await sendTelegramMessage(
            chatId,
            `👋 أهلاً بك في بوت تشغيل <b>RAMY STORE</b>\nرقم الـ Chat ID الخاص بك هو:\n<code>${chatId}</code>\nانسخ الرقم وأرسله لإدارة المتجر لربط حسابك.`
          ).catch(() => {});
        }
        res.status(200).send('OK');
        return;
      }

      const cb = update.callback_query;
      if (!cb || !cb.data) {
        res.status(200).send('OK');
        return;
      }

      const parts = cb.data.toString().split(':');
      const action = parts[0];
      const orderId = parts[1] || '';
      const supplierId = parts[2] || '';

      const db = admin.firestore();
      const orderRef = db.collection(ON_DEMAND_COLLECTIONS.orders).doc(orderId);
      const orderSnap = await orderRef.get();

      let answerText = 'تم استلام ردك';

      if (orderSnap.exists) {
        const order = orderSnap.data() || {};
        const code = order.orderNumber ? `OD-${order.orderNumber}` : orderId.slice(0, 8);

        if (action === 'od_sup_ok') {
          const nextStatus = order.assignedRunnerId ? 'runnerAssigned' : 'supplierConfirmed';
          await orderRef.update({
            status: nextStatus,
            slaExpiresAt: null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          if (supplierId) {
            await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(supplierId).update({
              totalOrdersConfirmed: admin.firestore.FieldValue.increment(1),
              pendingBalance: admin.firestore.FieldValue.increment(Number(order.totalWholesaleCost || 0)),
            }).catch(() => {});
          }
          answerText = `✅ تم تأكيد حجز ${code}`;
        } else if (action === 'od_sup_no') {
          await orderRef.update({
            status: 'rescueNeeded',
            slaExpiresAt: null,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          if (supplierId) {
            await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(supplierId).update({
              totalOrdersRejected: admin.firestore.FieldValue.increment(1),
            }).catch(() => {});
          }
          answerText = `تم تسجيل اعتذار المورد لـ ${code}`;
        } else if (action === 'od_run_pickup') {
          await orderRef.update({
            status: 'pickedUpFromSupplier',
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          answerText = `📥 تم تسجيل استلام ${code}`;
        }
      }

      if (token && cb.id) {
        await axios.post(`https://api.telegram.org/bot${token}/answerCallbackQuery`, {
          callback_query_id: cb.id,
          text: answerText,
        }).catch(() => {});

        if (cb.message?.chat?.id) {
          await sendTelegramMessage(
            cb.message.chat.id,
            `✔️ <b>${answerText}</b>`
          ).catch(() => {});
        }
      }

      res.status(200).send('OK');
    } catch (err) {
      console.error("Telegram Webhook Error:", err.message);
      res.status(200).send('OK');
    }
  }
);

// =======================================================
// 12. [On-Demand] مزامنة كتالوج المورد من Google Sheet مع فحص الحجر الصحي
// =======================================================
function convertSheetUrlToCsv(rawUrl) {
  const url = (rawUrl || '').toString().trim();
  const match = /\/spreadsheets\/d\/([a-zA-Z0-9-_]+)/.exec(url);
  if (match && match[1]) {
    const gidMatch = /[?#&]gid=(\d+)/.exec(url);
    const gid = gidMatch ? gidMatch[1] : '0';
    return `https://docs.google.com/spreadsheets/d/${match[1]}/export?format=csv&gid=${gid}`;
  }
  return url;
}

function parseSimpleCsvLine(line) {
  const result = [];
  let cur = '';
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    if (ch === '"') {
      inQuotes = !inQuotes;
    } else if (ch === ',' && !inQuotes) {
      result.push(cur.trim());
      cur = '';
    } else {
      cur += ch;
    }
  }
  result.push(cur.trim());
  return result;
}

exports.syncOnDemandSupplierSheet = onCall({ timeoutSeconds: 60 }, async (request) => {
  const supplierId = (request.data?.supplierId || '').toString().trim();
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

  const cfgSnap = await db.collection(ON_DEMAND_COLLECTIONS.settings).doc(ON_DEMAND_COLLECTIONS.mainConfigDoc).get();
  const config = cfgSnap.exists ? (cfgSnap.data() || {}) : {};
  const maxChangePct = Number(config.priceSanityMaxChangePercent ?? 25);

  const csvUrl = convertSheetUrlToCsv(supplier.googleSheetUrl);
  const resp = await axios.get(csvUrl, { timeout: 20000 });
  const rows = resp.data.toString().split(/\r?\n/).filter((r) => r.trim().length > 0);
  if (rows.length <= 1) {
    return { updatedCount: 0, stagingCount: 0, quarantinedCount: 0 };
  }

  const headers = parseSimpleCsvLine(rows[0]).map((h) => h.toLowerCase());
  const nameIdx = headers.findIndex((h) => ['name', 'product', 'title', 'الاسم', 'المنتج'].includes(h));
  const priceIdx = headers.findIndex((h) => ['price', 'wholesale', 'cost', 'السعر', 'الجملة'].includes(h));
  const brandIdx = headers.findIndex((h) => ['brand', 'الماركة'].includes(h));
  const modelIdx = headers.findIndex((h) => ['model', 'sku', 'الموديل'].includes(h));

  if (nameIdx === -1 || priceIdx === -1) {
    throw new HttpsError("invalid-argument", "يجب أن يحتوي الشيت على عمودي الاسم (name) والسعر (price)");
  }

  const prodSnap = await db.collection(ON_DEMAND_COLLECTIONS.products).get();
  let updatedCount = 0;
  let stagingCount = 0;
  let quarantinedCount = 0;
  const now = admin.firestore.FieldValue.serverTimestamp();

  for (let i = 1; i < rows.length; i++) {
    const cols = parseSimpleCsvLine(rows[i]);
    const name = (cols[nameIdx] || '').toString().trim();
    const price = Number((cols[priceIdx] || '0').toString().replace(/[^0-9.]/g, ''));
    if (!name || !Number.isFinite(price) || price <= 0) continue;

    const brand = brandIdx >= 0 ? (cols[brandIdx] || '').toString().trim() : '';
    const modelNumber = modelIdx >= 0 ? (cols[modelIdx] || '').toString().trim() : '';
    const normKey = odNormalizeKey(brand, modelNumber);

    const matchedDoc = prodSnap.docs.find((d) => {
      const pd = d.data() || {};
      if (pd.isArchived === true) return false;
      if (normKey && pd.normalizedMatchKey === normKey) return true;
      return (pd.name || '').toString().trim().toLowerCase() === name.toLowerCase();
    });

    if (matchedDoc) {
      const pd = matchedDoc.data() || {};
      const offers = Array.isArray(pd.supplierOffers) ? [...pd.supplierOffers] : [];
      const idx = offers.findIndex((o) => o.supplierId === supplierId);
      const prevPrice = idx >= 0 ? Number(offers[idx].wholesalePrice || 0) : 0;

      const isAnomaly = prevPrice > 0 && ((Math.abs(price - prevPrice) / prevPrice) * 100) > maxChangePct;
      if (isAnomaly) {
        quarantinedCount++;
        stagingCount++;
        await db.collection(ON_DEMAND_COLLECTIONS.staging).add({
          type: 'quarantinePriceAnomaly',
          status: 'pending',
          supplierId,
          supplierName: supplier.name || '',
          sourceType: 'googleSheet',
          messageHash: odComputeHash(`${supplierId}|${name}|${price}`),
          aiNameSuggestions: [name],
          selectedName: name,
          brand,
          modelNumber,
          normalizedMatchKey: normKey,
          suggestedCategory: pd.category || 'Uncategorized',
          suggestedSubCategory: pd.subCategory || 'Uncategorized',
          extractedWholesalePrice: price,
          previousWholesalePrice: prevPrice,
          calculatedSellingPrice: odCalculateSelling(price, config),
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
        supplierName: supplier.name || '',
        wholesalePrice: price,
        previousWholesalePrice: prevPrice > 0 ? prevPrice : price,
        isAvailable: true,
        isSupplierActive: supplier.isActive !== false,
        lastSyncedAt: admin.firestore.Timestamp.now(),
      };
      if (idx >= 0) offers[idx] = newOffer;
      else offers.push(newOffer);

      const bestSell = odCalculateSelling(price, config);
      await matchedDoc.ref.update({
        supplierOffers: offers,
        cachedBestWholesalePrice: price,
        cachedBestSellingPrice: pd.manualPriceOverride || bestSell,
        cachedBestSupplierId: supplierId,
        cachedBestSupplierName: supplier.name || '',
        isFrozen: false,
        lastSyncedAt: admin.firestore.Timestamp.now(),
        updatedAt: admin.firestore.Timestamp.now(),
      });
      updatedCount++;
    } else {
      stagingCount++;
      await db.collection(ON_DEMAND_COLLECTIONS.staging).add({
        type: 'newItem',
        status: 'pending',
        supplierId,
        supplierName: supplier.name || '',
        sourceType: 'googleSheet',
        messageHash: odComputeHash(`${supplierId}|${name}|${price}`),
        aiNameSuggestions: [name],
        selectedName: name,
        brand,
        modelNumber,
        normalizedMatchKey: normKey,
        suggestedCategory: 'Uncategorized',
        suggestedSubCategory: 'Uncategorized',
        extractedWholesalePrice: price,
        previousWholesalePrice: 0,
        calculatedSellingPrice: odCalculateSelling(price, config),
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
// 13. [On-Demand] فحص مهلة SLA للأوردرات وتجميد المنتجات المنتهية (كل 5 دقائق)
// =======================================================
exports.sweepOnDemandSlaAndTtl = onSchedule(
  { schedule: "every 5 minutes", secrets: ["TELEGRAM_BOT_TOKEN"] },
  async () => {
    const db = admin.firestore();
    const cfgSnap = await db.collection(ON_DEMAND_COLLECTIONS.settings).doc(ON_DEMAND_COLLECTIONS.mainConfigDoc).get();
    const config = cfgSnap.exists ? (cfgSnap.data() || {}) : {};
    const nowTs = admin.firestore.Timestamp.now();
    const nowMs = Date.now();

    // 1. فحص الأوردرات التي تجاوزت مهلة رد المورد (SLA)
    const awaitingSnap = await db
      .collection(ON_DEMAND_COLLECTIONS.orders)
      .where('status', 'in', ['awaitingSupplier', 'escalatedToBackup'])
      .get();

    for (const doc of awaitingSnap.docs) {
      const order = doc.data() || {};
      const exp = order.slaExpiresAt;
      if (!exp || typeof exp.toMillis !== 'function') continue;
      if (exp.toMillis() > nowMs) continue;

      const failedSupId = (order.activeSupplierId || '').toString().trim();
      const items = Array.isArray(order.items) ? order.items : [];
      const primaryItem = items[0] || {};
      const attempted = new Set(Array.isArray(primaryItem.attemptedSupplierIds) ? primaryItem.attemptedSupplierIds : []);
      if (failedSupId) attempted.add(failedSupId);

      if (failedSupId) {
        await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(failedSupId).update({
          totalOrdersTimedOut: admin.firestore.FieldValue.increment(1),
        }).catch(() => {});
      }

      let escalated = false;
      if (primaryItem.productId) {
        const pSnap = await db.collection(ON_DEMAND_COLLECTIONS.products).doc(primaryItem.productId).get();
        if (pSnap.exists) {
          const pd = pSnap.data() || {};
          const offers = Array.isArray(pd.supplierOffers) ? pd.supplierOffers : [];
          const backup = offers
            .filter((o) => o.isAvailable !== false && o.isSupplierActive !== false && !attempted.has(o.supplierId))
            .sort((a, b) => Number(a.wholesalePrice || 0) - Number(b.wholesalePrice || 0))[0];

          if (backup) {
            escalated = true;
            const qty = Number(primaryItem.quantity || 1);
            const newWholesale = odRoundMoney(Number(backup.wholesalePrice || 0) * qty);
            const updatedItems = items.map((it, idx) => idx === 0 ? {
              ...it,
              supplierId: backup.supplierId,
              supplierName: backup.supplierName,
              unitWholesaleCost: Number(backup.wholesalePrice || 0),
              attemptedSupplierIds: [...attempted, backup.supplierId],
              supplierItemStatus: 'pending',
            } : it);

            const slaMins = Number(config.supplierSlaMinutes || 25);
            await doc.ref.update({
              status: 'escalatedToBackup',
              items: updatedItems,
              totalWholesaleCost: newWholesale,
              activeSupplierId: backup.supplierId,
              activeSupplierName: backup.supplierName,
              slaExpiresAt: admin.firestore.Timestamp.fromMillis(nowMs + slaMins * 60 * 1000),
              escalationCount: Number(order.escalationCount || 0) + 1,
              updatedAt: nowTs,
            });

            // إرسال تنبيه تلقائي لبوت المورد البديل إن كان مربوطاً بتليجرام
            const backupSupSnap = await db.collection(ON_DEMAND_COLLECTIONS.suppliers).doc(backup.supplierId).get();
            const backupChatId = backupSupSnap.exists ? (backupSupSnap.data()?.telegramChatId || '').toString().trim() : '';
            if (backupChatId) {
              const code = order.orderNumber ? `OD-${order.orderNumber}` : doc.id.slice(0, 8);
              const itemLines = updatedItems
                .map((i) => `• <b>${i.productName || 'منتج'}</b> — الكمية: <b>${i.quantity || 1}</b> — الجملة: <b>${i.unitWholesaleCost || 0}</b> ج.م`)
                .join('\n');
              const msg =
                `⚡ <b>طلب حجز بضاعة (تصعيد تلقائي) — RAMY STORE</b>\n` +
                `كود الأوردر: <b>${code}</b>\n` +
                `المورد: ${backup.supplierName || ''}\n` +
                `-----------------\n` +
                `${itemLines}\n` +
                `-----------------\n` +
                `إجمالي الجملة: <b>${newWholesale}</b> ج.م\n` +
                `يرجى تأكيد التوفر أو الاعتذار خلال المهلة المحددة:`;
              const keyboard = {
                inline_keyboard: [
                  [
                    { text: '✅ متاح ومحجوز', callback_data: `od_sup_ok:${doc.id}:${backup.supplierId}` },
                    { text: '❌ غير متاح / بديل', callback_data: `od_sup_no:${doc.id}:${backup.supplierId}` },
                  ],
                ],
              };
              await sendTelegramMessage(backupChatId, msg, keyboard).catch(() => {});
            }
          }
        }
      }

      if (!escalated) {
        await doc.ref.update({
          status: 'rescueNeeded',
          slaExpiresAt: null,
          updatedAt: nowTs,
        });
      }
    }

    // 2. فحص الصلاحية المتدرجة (TTL) للمنتجات النشطة غير المجمدة
    if (config.autoFreezeDisappearedItems !== false) {
      const catTtl = config.categoryTtlHours || {};
      const defaultTtl = Number(config.defaultTtlHours || 72);
      const prodSnap = await db
        .collection(ON_DEMAND_COLLECTIONS.products)
        .where('isArchived', '==', false)
        .where('isActive', '==', true)
        .where('isFrozen', '==', false)
        .get();

      for (const doc of prodSnap.docs) {
        const pd = doc.data() || {};
        const offers = Array.isArray(pd.supplierOffers) ? pd.supplierOffers : [];
        const hasConsignment = offers.some((o) => o.isConsignment === true && Number(o.consignmentQty || 0) > 0);
        if (hasConsignment) continue;

        const ttlHours = Number(catTtl[pd.category] ?? defaultTtl);
        const maxAgeMs = ttlHours * 3600 * 1000;
        const hasFreshOffer = offers.some((o) => {
          if (o.isAvailable === false || o.isSupplierActive === false) return false;
          const sync = o.lastSyncedAt;
          if (!sync || typeof sync.toMillis !== 'function') return false;
          return (nowMs - sync.toMillis()) <= maxAgeMs;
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