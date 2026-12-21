// SPGS Mobile API - Supabase Edge Function (deploy --no-verify-jwt).
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, MOBILE_ALLOWED_ORIGINS (optional).
// Legacy SPGS password is checked server-side ONLY; never sent back to app.
const url = Deno.env.get('SUPABASE_URL') || '';
const secret = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
const workspace = 'softcreation_main';
const encoder = new TextEncoder();
const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'apikey, authorization, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};

function respond(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, 'Content-Type': 'application/json' } });
}
function fail(message: string, status = 400) {
  return respond({ error: message }, status);
}
function norm(v: unknown) {
  return String(v ?? '').trim().toLowerCase().replace(/\s+/g, ' ');
}
function id(prefix: string) {
  return prefix + '_' + crypto.randomUUID().replace(/-/g, '').slice(0, 16);
}
function asObj(v: unknown): Record<string, any> {
  return v && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, any>) : {};
}
async function digest(value: string) {
  return [...new Uint8Array(await crypto.subtle.digest('SHA-256', encoder.encode(value)))]
    .map(b => b.toString(16).padStart(2, '0'))
    .join('');
}
async function db(path: string, method = 'GET', body?: unknown) {
  if (!url || !secret) {
    throw new Error('Supabase configuration missing (SUPABASE_URL or SUPABASE_SERVICE_ROLE_KEY)');
  }
  const r = await fetch(url + '/rest/v1/' + path, {
    method,
    headers: {
      apikey: secret,
      Authorization: 'Bearer ' + secret,
      'Content-Type': 'application/json',
      Prefer: method === 'GET' ? '' : 'resolution=merge-duplicates,return=representation'
    },
    body: body === undefined ? undefined : JSON.stringify(body)
  });
  if (!r.ok) {
    const errBody = await r.text();
    throw new Error('Database operation failed (' + r.status + '): ' + errBody.slice(0, 140));
  }
  const t = await r.text();
  return t ? JSON.parse(t) : [];
}

const eq = (s: string) => encodeURIComponent(s);

async function getUser(username: string) {
  const clean = String(username || '').trim();
  if (!clean) return null;
  const r = await db('spgs_users?username=ilike.' + eq(clean) + '&select=*&limit=1');
  if (!r.length) return null;
  const raw = r[0];
  const payload = asObj(raw.payload);
  return { ...payload, ...raw, payload };
}

function publicUser(u: any, isIntroducer = false) {
  const p = asObj(u.payload);
  return {
    username: u.username,
    display: u.display || p.display || u.username,
    role: u.role || p.role || 'user',
    companyLinkType: u.company_link_type || u.companyLinkType || p.companyLinkType || p.company_link_type || '',
    companyLinkId: u.company_link_id || u.companyLinkId || p.companyLinkId || p.company_link_id || '',
    priceCategoryIds: Array.isArray(u.price_category_ids)
      ? u.price_category_ids
      : Array.isArray(u.priceCategoryIds)
        ? u.priceCategoryIds
        : Array.isArray(p.priceCategoryIds)
          ? p.priceCategoryIds
          : Array.isArray(p.price_category_ids)
            ? p.price_category_ids
            : [],
    isIntroducer: Boolean(
      isIntroducer ||
      u.role === 'introducer' ||
      p.role === 'introducer' ||
      u.company_link_type === 'introducer' ||
      p.companyLinkType === 'introducer'
    )
  };
}

function canUse(u: any) {
  if (!u) return false;
  if (u.active === false) return false;
  if (u.role === 'admin' || u.role === 'manager') return true;
  if (u.company_link_type === 'introducer' || u.companyLinkType === 'introducer' || u.role === 'introducer') return true;
  const perms = Array.isArray(u.permissions) ? u.permissions : [];
  if (perms.includes('branch_portal') || perms.includes('view_quotes') || perms.includes('customers')) return true;
  return true;
}

async function authenticate(req: Request) {
  const header = req.headers.get('authorization') || '';
  const token = header.startsWith('Bearer ') ? header.substring(7) : '';
  if (!token) return null;
  try {
    const rows = await db(
      'spgs_mobile_sessions?token_hash=eq.' +
      eq(await digest(token)) +
      '&revoked_at=is.null&expires_at=gt.' +
      eq(new Date().toISOString()) +
      '&select=username&limit=1'
    );
    const u = rows.length ? await getUser(rows[0].username) : null;
    return canUse(u) ? u : null;
  } catch (err) {
    console.error('Session lookup warning:', err);
    return null;
  }
}

async function entities(type: string) {
  const rows = await db(
    'spgs_entities?workspace=eq.' +
    eq(workspace) +
    '&entity_type=eq.' +
    eq(type) +
    '&select=payload,id&order=sort_order.asc&limit=1000'
  );
  return rows.map((r: any) => ({ ...asObj(r.payload), id: asObj(r.payload).id || r.id }));
}

async function requestsList() {
  const rows = await db('spgs_quote_requests?workspace=eq.' + eq(workspace) + '&select=payload,id,request_no,status,requester&limit=500');
  return rows.map((r: any) => ({ ...asObj(r.payload), id: r.id, requestNo: r.request_no, status: r.status, requester: r.requester }));
}

async function fetchPriceCategories(): Promise<any[]> {
  try {
    const rows = await db(
      'spgs_entities?workspace=eq.' +
      eq(workspace) +
      '&entity_type=in.("priceCategories","price_categories")&select=payload,id&order=sort_order.asc&limit=1000'
    );
    return rows.map((r: any) => ({ ...asObj(r.payload), id: asObj(r.payload).id || r.id }));
  } catch (err) {
    console.warn('Price categories load warning:', err);
    return [];
  }
}

async function fetchPricingSettings(): Promise<Record<string, any>> {
  const fallback = {
    materialRates: { 'TT': 148, 'ELP HYBRID': 176, 'PVC': 215, 'DT ECO': 128, 'HIGHSTICK': 148 },
    core: 0.1,
    strappingRoll: 350,
    stretchFilm: 700,
    service: 42,
    scaleService: 19.46,
    vat: 18
  };
  try {
    const rows = await db(
      'spgs_entities?workspace=eq.' +
      eq(workspace) +
      '&entity_type=eq.settings&select=payload&limit=1'
    );
    const p = asObj(rows?.[0]?.payload);
    const pr = asObj(p.pricing);
    const rates = { ...fallback.materialRates, ...asObj(pr.materialRates) };
    return {
      materialRates: rates,
      core: Number(pr.core ?? fallback.core),
      strappingRoll: Number(pr.strappingRoll ?? fallback.strappingRoll),
      stretchFilm: Number(pr.stretchFilm ?? fallback.stretchFilm),
      service: Number(pr.service ?? fallback.service),
      scaleService: Number(pr.scaleService ?? fallback.scaleService),
      vat: Number(pr.vat ?? p.vat ?? fallback.vat)
    };
  } catch (err) {
    console.warn('Pricing settings load warning:', err);
    return fallback;
  }
}

async function fetchDevices(): Promise<any[]> {
  try {
    const rows = await db(
      'spgs_entities?workspace=eq.' +
      eq(workspace) +
      '&entity_type=in.("devices","device")&select=payload,id&order=sort_order.asc&limit=1000'
    );
    const dbDevices = rows.map((r: any) => {
      const p = asObj(r.payload);
      return {
        id: String(p.id || r.id),
        name: String(p.name || 'Device'),
        model: String(p.model || ''),
        brand: String(p.brand || ''),
        serial: String(p.serial || ''),
        price: Number(p.price || 0),
        cost: Number(p.cost || 0),
        stock: Number(p.stock || 0),
        warranty: String(p.warranty || '1 Year Warranty'),
        features: String(p.features || ''),
        supplier: String(p.supplier || ''),
        isScanner: Boolean(p.isScanner || norm(p.name + ' ' + p.model).includes('scanner')),
        image: String(p.image || p.imageUrl || p.photo || p.img || ''),
        categoryIds: Array.isArray(p.categoryIds) ? p.categoryIds : []
      };
    });

    return dbDevices;
  } catch (err) {
    console.warn('Devices load warning:', err);
    return [];
  }
}

async function fetchSupplies(): Promise<any[]> {
  try {
    const rows = await db(
      'spgs_entities?workspace=eq.' +
      eq(workspace) +
      '&entity_type=in.("productItems","product_items","products","supplies")&select=payload,id&order=sort_order.asc&limit=1000'
    );
    const dbSupplies = rows.map((r: any) => {
      const p = asObj(r.payload);
      const isRibbon = p.type === 'ribbon';
      const label = isRibbon
        ? `${p.width || ''}mm x ${p.length || ''}m ${p.material || ''} Ribbon ${p.color || ''}`.replace(/\s+/g, ' ').trim()
        : `${p.width || ''}mm x ${p.diameter || ''}mm ${p.paperType || ''} POS Paper Roll ${p.coating || ''}`.replace(/\s+/g, ' ').trim();

      return {
        id: String(p.id || r.id),
        name: String(p.name || label || (isRibbon ? 'Thermal Ribbon' : 'POS Paper Roll')),
        type: String(p.type || (isRibbon ? 'ribbon' : 'paper')),
        size: isRibbon
          ? `${p.width || ''}mm x ${p.length || ''}m`
          : `${p.width || ''}mm x ${p.diameter || ''}mm`,
        material: isRibbon
          ? `${p.material || ''} / ${p.color || ''}`.replace(/^\s*\/|\/\s*$/g, '').trim()
          : `${p.paperType || ''} / ${p.coating || ''}`.replace(/^\s*\/|\/\s*$/g, '').trim(),
        unit: String(p.unit || 'Rolls'),
        price: Number(p.price || 0),
        cost: Number(p.cost || 0),
        supplier: String(p.supplier || ''),
        image: String(p.image || p.imageUrl || p.photo || p.img || ''),
        categoryIds: Array.isArray(p.categoryIds) ? p.categoryIds : []
      };
    });

    return dbSupplies;
  } catch (err) {
    console.warn('Supplies load warning:', err);
    return [];
  }
}

async function allowedPriceCategoriesFor(u: any): Promise<any[]> {
  const dbCats = await fetchPriceCategories();

  const defaultTiers = [
    { id: 'margin30', name: '30% Margin', margin: 30, factor: 1.4286, base: 'full', color: '#167B65', appliesTo: ['label'] },
    { id: 'margin20', name: '20% Margin', margin: 20, factor: 1.2500, base: 'full', color: '#23869A', appliesTo: ['label'] },
    { id: 'margin15', name: '15% Margin', margin: 15, factor: 1.1765, base: 'full', color: '#486CC9', appliesTo: ['label'] },
    { id: 'margin10', name: '10% Margin', margin: 10, factor: 1.1111, base: 'full', color: '#8652B9', appliesTo: ['label'] },
    { id: 'distributor', name: 'Distributor', margin: 50, factor: 2.0000, base: 'full', color: '#B66A20', appliesTo: ['label'] },
    { id: 'wayamba', name: 'Wayamba', margin: 40, factor: 1.6667, base: 'full', color: '#C45173', appliesTo: ['label'] },
    { id: 'special', name: 'SPECIAL', margin: 30, factor: 1.4286, base: 'full', color: '#D97706', appliesTo: ['label'] },
    { id: 'end', name: 'END USER', margin: 59.59, factor: 2.4745, base: 'scale', color: '#059669', appliesTo: ['label'] },
    { id: 'scale', name: 'SCALE', margin: 11.16, factor: 1.1256, base: 'scale', color: '#6366F1', appliesTo: ['label'] }
  ];

  const sourceList = (dbCats && dbCats.length > 0) ? dbCats : defaultTiers;

  // Keep all active categories across label, device, and product (matching SPGS allowedCats).
  const activeCats = sourceList.filter((c: any) => c.active !== false);

  const userCatIds: string[] = (
    Array.isArray(u.price_category_ids)
      ? u.price_category_ids
      : Array.isArray(u.priceCategoryIds)
        ? u.priceCategoryIds
        : []
  ).map((id: any) => String(id));

  let matched: any[] = [];
  if (u.role === 'admin') {
    matched = activeCats;
  } else if (userCatIds.length > 0) {
    matched = activeCats.filter((c: any) => userCatIds.includes(String(c.id)));
  }

  const isAdmin = u.role === 'admin';

  return matched.map((c: any) => {
    const margin = Number(c.margin || 0);
    const factor = Number(c.factor) > 0 ? Number(c.factor) : (margin > 0 && margin < 100 ? 1 / (1 - margin / 100) : 1.4286);
    const calculatedMargin = margin > 0 ? margin : Number(((1 - 1 / factor) * 100).toFixed(2));
    const appliesTo = Array.isArray(c.appliesTo) && c.appliesTo.length
      ? c.appliesTo.map((x: any) => String(x))
      : ['label'];

    let displayName = String(c.name || (isAdmin ? `${calculatedMargin}% Margin` : 'Approved Price')).trim();
    if (!isAdmin) {
      displayName = displayName
        .replace(/\s*\(\s*\d+(\.\d+)?\s*%\s*(margin)?\s*\)/gi, '')
        .replace(/\s*\[\s*\d+(\.\d+)?\s*%\s*(margin)?\s*\]/gi, '')
        .replace(/(\s*[•·\-–/|:]\s*)?\d+(\.\d+)?\s*%\s*(margin)?/gi, '')
        .replace(/^(margin|approved margin)\s*/gi, '')
        .replace(/\s*(margin|approved margin)$/gi, '')
        .replace(/\s*\(\s*\)/g, '')
        .replace(/\s*\[\s*\]/g, '')
        .replace(/[\s•·\-–/|:]+$/g, '')
        .trim();
      if (!displayName || displayName.toLowerCase() === 'margin') {
        displayName = 'Approved Price';
      }
    }

    return {
      id: String(c.id),
      name: displayName,
      rawName: String(c.name || ''),
      margin: isAdmin ? calculatedMargin : 0,
      factor,
      base: String(c.base || 'full').toLowerCase() === 'scale' ? 'scale' : 'full',
      color: String(c.color || '#079c9f'),
      approval: Boolean(c.approval),
      appliesTo
    };
  });
}

async function docsFor(u: any) {
  const [allDocs, allCustomers, allRequests, allIntroducers] = await Promise.all([
    entities('docs').catch(e => { console.error('docs entity load warning:', e); return []; }),
    entities('customers').catch(e => { console.error('customers entity load warning:', e); return []; }),
    requestsList().catch(e => { console.error('requests load warning:', e); return []; }),
    entities('introducers').catch(() => [])
  ]);
  const docs = new Map(allDocs.map((d: any) => [d.id, d]));
  const reqMap = new Map(allRequests.map((r: any) => [r.id, r]));
  const allowed = new Set<string>();

  // Collect all potential tokens for user u
  const introIds = new Set<string>();
  const introNames = new Set<string>();

  const uId = String(u.id || '').toLowerCase().trim();
  const uUser = String(u.username || '').toLowerCase().trim();
  const uDisp = String(u.display || '').toLowerCase().trim();
  const uEmail = String(u.email || '').toLowerCase().trim();
  const uLinkId = String(u.company_link_id || u.companyLinkId || '').toLowerCase().trim();

  if (uId) introIds.add(uId);
  if (uUser) {
    introIds.add(uUser);
    introNames.add(uUser);
  }
  if (uDisp) introNames.add(uDisp);
  if (uLinkId) introIds.add(uLinkId);

  // Scan allIntroducers: match user by id, name, email, or ref
  for (const intro of allIntroducers) {
    const iId = String(intro.id || '').toLowerCase().trim();
    const iName = String(intro.name || '').toLowerCase().trim();
    const iEmail = String(intro.email || '').toLowerCase().trim();
    const iRef = String(intro.ref || '').toLowerCase().trim();

    const matchesUser =
      (iId && introIds.has(iId)) ||
      (iName && (introNames.has(iName) || iName === uUser || iName === uDisp)) ||
      (iEmail && (iEmail === uUser || (uEmail && iEmail === uEmail))) ||
      (iRef && (iRef === uUser || iRef === uDisp));

    if (matchesUser) {
      if (iId) introIds.add(iId);
      if (iName) introNames.add(iName);
    }
  }

  // Check all customers: resolve introduced customers via "Introduced By" field (c.introducerId, c.introducer, c.introducerName, c.introducedBy)
  for (const c of allCustomers) {
    const cId = String(c.id || '');
    if (!cId) continue;

    if (u.role === 'admin') {
      allowed.add(cId);
      continue;
    }

    // Direct company link (if user is linked to customer company)
    const linkType = String(u.company_link_type || u.companyLinkType || '').toLowerCase();
    if (uLinkId && linkType === 'customer' && uLinkId === cId.toLowerCase()) {
      allowed.add(cId);
      continue;
    }

    // Check Introduced By field from web app Customer Master
    const cIntroId = String(c.introducerId || c.introducer_id || '').toLowerCase().trim();
    const cIntroName = String(c.introducer || c.introducerName || c.introducedBy || '').toLowerCase().trim();
    const cRefUser = String(c.referralUsername || c.referral_username || '').toLowerCase().trim();
    const cRefUserId = String(c.referralUserId || c.referral_user_id || '').toLowerCase().trim();
    const cRefDisp = String(c.referralDisplay || c.referral_display || '').toLowerCase().trim();

    const isIntroduced =
      (cIntroId && introIds.has(cIntroId)) ||
      (cIntroName && introNames.has(cIntroName)) ||
      (cRefUser && cRefUser === uUser) ||
      (cRefUserId && introIds.has(cRefUserId)) ||
      (cRefDisp && introNames.has(cRefDisp));

    if (isIntroduced) {
      allowed.add(cId);
      continue;
    }

    // Secondary fallback: account manager / ownerUser
    const cOwner = String(c.ownerUser || c.owner_user || '').toLowerCase().trim();
    if (cOwner && cOwner === uUser) {
      allowed.add(cId);
    }
  }

  const eligible = allDocs
    .filter((d: any) => {
      if (d.type !== 'PI' || !d.sourceQuoteId) return false;
      const q: any = docs.get(d.sourceQuoteId);
      if (!q || q.type !== 'Q') return false;
      const req: any = q.sourceBranchRequestId ? reqMap.get(q.sourceBranchRequestId) : null;
      const dCustId = String(d.customerId || d.customer?.id || '');
      const qCustId = String(q.customerId || q.customer?.id || '');
      return (
        u.role === 'admin' ||
        req?.requester === u.username ||
        allowed.has(dCustId) ||
        allowed.has(qCustId) ||
        d.ownerUser === u.username ||
        q.ownerUser === u.username ||
        d.createdByUser === u.username ||
        q.createdByUser === u.username
      );
    })
    .sort(
      (a: any, b: any) =>
        Number(b.created || Date.parse(b.createdAt || b.date || '') || 0) -
        Number(a.created || Date.parse(a.createdAt || a.date || '') || 0)
    );

  // Return all authorized customers for selection across Prices, Orders, and Requests
  const authorizedCustomers = allCustomers
    .filter((c: any) => u.role === 'admin' || allowed.has(String(c.id)))
    .map((c: any) => ({
      id: String(c.id),
      name: String(c.name || 'Customer'),
      phone: String(c.phone || ''),
      email: String(c.email || ''),
      address: String(c.delivery || c.address || ''),
      priceCategoryIds: Array.isArray(c.priceCategoryIds) ? c.priceCategoryIds.map((x: any) => String(x)) : []
    }))
    .sort((a: any, b: any) => a.name.localeCompare(b.name));

  const isIntroUser =
    u.role === 'introducer' ||
    u.company_link_type === 'introducer' ||
    u.companyLinkType === 'introducer' ||
    (u.role !== 'admin' && authorizedCustomers.length > 0);

  return { eligible, customers: authorizedCustomers, docs, allCustomers, allowed, isIntroUser };
}

async function fetchItemImageMap(): Promise<Map<string, string>> {
  const map = new Map<string, string>();
  try {
    const imgRows = await db('spgs_item_images?select=item_id,item_name,public_url,file_path,bucket&limit=2000');
    for (const r of (imgRows || [])) {
      const publicUrl = r.public_url || (r.bucket && r.file_path ? `${url}/storage/v1/object/public/${r.bucket}/${r.file_path}` : '');
      if (publicUrl) {
        if (r.item_id) map.set(String(r.item_id).trim(), publicUrl);
        if (r.item_name) map.set(norm(r.item_name), publicUrl);
      }
    }
  } catch (_) { }

  try {
    const rows = await db(
      'spgs_entities?workspace=eq.' +
      eq(workspace) +
      '&entity_type=in.("items","productItems","devices")&select=payload,id&limit=2000'
    );
    for (const r of (rows || [])) {
      const p = asObj(r.payload);
      const img = String(p.imageUrl || p.image || p.photo || p.img || p.public_url || '').trim();
      if (!img) continue;
      const itemId = String(p.id || r.id || '').trim();
      if (itemId) map.set(itemId, img);
      if (p.desc) map.set(norm(p.desc), img);
      if (p.name) map.set(norm(p.name), img);
      const spec = [p.desc, p.size, p.material, p.layout].filter(Boolean).map(norm).join(' ');
      if (spec) map.set(spec, img);
      if (p.type === 'ribbon') {
        const ribbonKey = norm(`${p.width}mm x ${p.length}m ${p.material} Ribbon ${p.color}`);
        map.set(ribbonKey, img);
      } else if (p.type === 'paper' || p.paperType) {
        const paperKey = norm(`${p.width}mm x ${p.diameter}mm ${p.paperType} POS Paper Roll`);
        map.set(paperKey, img);
      }
    }
  } catch (err) {
    console.warn('Item images entity load warning:', err);
  }

  return map;
}

function fingerprint(l: any) {
  if (l.itemId) return `${l.kind || 'item'}::${l.itemId}`;
  return [l.kind || 'label', l.desc || '', l.size || '', l.material || '', l.layout || '', l.pcs || '', l.unit || '']
    .map(norm)
    .join('::');
}

function priceItems(eligible: any[], customerId: string, docs: Map<string, any>, customerName?: string, imageMap?: Map<string, string>) {
  const output = new Map<string, any>();
  const normTarget = norm(customerName || '');
  for (const pi of eligible) {
    const piCustId = String(pi.customerId || pi.customer?.id || '');
    const piCustName = norm(pi.customer?.name || pi.customerName || '');
    const isCust = (customerId && piCustId === customerId) || (normTarget && piCustName === normTarget);
    if (!isCust) continue;
    for (const l of pi.lines || []) {
      if (l.use === false || !(Number(l.price) > 0)) continue;
      const fp = fingerprint(l);
      if (output.has(fp)) continue;
      const q = docs.get(pi.sourceQuoteId);

      let img = String(l.imageUrl || l.image || l.img || l.photo || '').trim();
      if (!img && imageMap) {
        const itemId = String(l.itemId || '').trim();
        const desc = norm(l.desc || '');
        const spec = [l.desc, l.size, l.material, l.layout].filter(Boolean).map(norm).join(' ');
        if (itemId && imageMap.has(itemId)) {
          img = imageMap.get(itemId)!;
        } else if (desc && imageMap.has(desc)) {
          img = imageMap.get(desc)!;
        } else if (spec && imageMap.has(spec)) {
          img = imageMap.get(spec)!;
        }
      }

      output.set(fp, {
        key: fp + '::' + pi.id,
        fingerprint: fp,
        kind: l.kind || 'label',
        itemId: l.itemId || '',
        desc: l.desc || 'ELP',
        size: l.size || '',
        material: l.material || '',
        layout: l.layout || '',
        pcs: l.pcs || '',
        unit: l.unit || 'Rolls',
        price: Number(l.price),
        priceTier: l.priceTier || 'Approved PI Price',
        image: img || '',
        imageUrl: img || '',
        sourcePIId: pi.id,
        sourcePISerial: pi.serial || '',
        sourceQuoteId: pi.sourceQuoteId,
        sourceQuoteSerial: q?.serial || '',
        customerId
      });
    }
  }
  return Array.from(output.values());
}

async function login(body: any) {
  const username = String(body.username || '').trim(),
    password = String(body.password || '');
  if (!username || !password) return fail('Username and password required');

  // Rate limiting lookup (non-fatal if table doesn't exist)
  let attempt: any = null;
  try {
    const lookup = await db('spgs_mobile_login_attempts?username=ilike.' + eq(username) + '&select=*&limit=1');
    attempt = lookup[0];
  } catch (err) {
    console.warn('Login attempts table lookup warning:', err);
  }

  if (attempt?.blocked_until && new Date(attempt.blocked_until) > new Date()) {
    return fail('Too many failed attempts. Try again in 15 minutes.', 429);
  }

  let user: any = null;
  try {
    user = await getUser(username);
  } catch (userErr: any) {
    console.error('User lookup failed:', userErr);
    throw new Error('User database lookup failed: ' + (userErr.message || userErr));
  }

  if (!user) return fail('Invalid username or password', 401);

  const passwordMatch = String(user.password ?? '') === password;
  const currentFailures = Number(attempt?.failures ?? attempt?.failed_attempts ?? 0);
  const count = passwordMatch ? 0 : currentFailures + 1;
  const blocked = !passwordMatch && count >= 5 ? new Date(Date.now() + 15 * 60 * 1000).toISOString() : null;

  // Persist attempt non-fatally using column names matching 001_mobile_only.sql
  try {
    await db('spgs_mobile_login_attempts', 'POST', {
      username: user.username,
      failures: count,
      blocked_until: blocked,
      updated_at: new Date().toISOString()
    });
  } catch (attemptErr) {
    console.warn('Could not update login attempts table (non-fatal):', attemptErr);
  }

  if (!passwordMatch) return fail('Invalid username or password', 401);
  if (!canUse(user)) return fail('Mobile Partner access not permitted. Contact your administrator.', 403);

  const token = crypto.randomUUID().replace(/-/g, '') + crypto.randomUUID().replace(/-/g, '');
  const expiresAt = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000).toISOString();

  try {
    await db('spgs_mobile_sessions', 'POST', {
      username: user.username,
      token_hash: await digest(token),
      created_at: new Date().toISOString(),
      expires_at: expiresAt
    });
  } catch (sessionErr: any) {
    console.error('Session write failed:', sessionErr);
    throw new Error('Session table error. Please run 001_mobile_only.sql in Supabase SQL editor: ' + (sessionErr.message || sessionErr));
  }

  const { customers, isIntroUser } = await docsFor(user);
  const [priceCategories, devices, supplies, pricing] = await Promise.all([
    allowedPriceCategoriesFor(user),
    fetchDevices(),
    fetchSupplies(),
    fetchPricingSettings()
  ]);
  return respond({
    token,
    expiresAt,
    user: publicUser(user, isIntroUser || customers.length > 0),
    priceCategories,
    devices,
    supplies,
    pricing
  });
}

async function handler(req: Request): Promise<Response> {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return fail('Method not allowed', 405);
  let body: any = {};
  try {
    body = await req.json();
  } catch {
    return fail('Invalid JSON');
  }
  const action = String(body.action || '');
  if (action === 'login') return login(body);

  if (action === 'set_courier_charge' || action === 'update_courier_charge' || action === 'get_order_courier') {
    const user = await authenticate(req);
    const reqApiKey = req.headers.get('apikey') || '';
    const isOrdexaOrAnon = reqApiKey.length > 20;
    if (!user && !isOrdexaOrAnon) return fail('Authorization required', 401);

    const soId = String(body.orderId || body.soId || body.source_so_id || '').trim();
    const soNo = String(body.soNo || body.sales_order_no || '').trim();

    if (!soId && !soNo) return fail('Sales Order ID or SO number required');

    let query = `spgs_sales_orders?workspace=eq.${eq(workspace)}&select=id,so_no,payload`;
    if (soId) query += `&id=eq.${eq(soId)}`;
    else if (soNo) query += `&so_no=eq.${eq(soNo)}`;
    query += '&limit=1';

    let rows = await db(query);
    if (!rows.length && (soId || soNo)) {
      const altVal = soId || soNo;
      rows = await db(`spgs_sales_orders?workspace=eq.${eq(workspace)}&so_no=eq.${eq(altVal)}&select=id,so_no,payload&limit=1`);
    }

    if (!rows.length) return fail('Sales order not found in SPGS', 404);

    const targetRow = rows[0];
    const so = targetRow.payload || {};

    if (action === 'get_order_courier') {
      return respond({
        ok: true,
        soId: targetRow.id,
        soNo: so.soNo || targetRow.so_no,
        courierCharge: Number(so.courierCharge || 0),
        courierName: String(so.courierName || ''),
        trackingNo: String(so.courierTrackingNo || so.trackingNo || ''),
        itemTotal: Number(so.total || 0),
        grandTotal: Number(so.total || 0) + Number(so.courierCharge || 0)
      });
    }

    const courierCharge = Number(body.courierCharge ?? body.courier_charge ?? 0);
    const courierName = String(body.courierName || body.courier || '').trim();
    const trackingNo = String(body.trackingNo || body.tracking || body.courierTrackingNo || '').trim();
    const note = String(body.note || '').trim();
    const now = new Date().toISOString();

    so.courierCharge = courierCharge;
    if (courierName) so.courierName = courierName;
    if (trackingNo) {
      so.courierTrackingNo = trackingNo;
      so.trackingNo = trackingNo;
    }
    so.updatedAt = now;
    so.history = Array.isArray(so.history) ? so.history : [];
    so.history.push({
      action: 'Courier Charge Updated',
      by: user ? (user.display || user.username) : 'Ordexa Fulfilment',
      username: user ? user.username : 'ordexa',
      at: now,
      note: `Courier charge: LKR ${courierCharge}${trackingNo ? ` • Tracking: ${trackingNo}` : ''}${note ? ` (${note})` : ''}`
    });

    await db(`spgs_sales_orders?workspace=eq.${eq(workspace)}&id=eq.${eq(targetRow.id)}`, 'PATCH', {
      payload: so,
      updated_at: now
    });

    try {
      const courierNote = `Courier: LKR ${courierCharge}${trackingNo ? ' • Track: ' + trackingNo : ''}`;
      await db(`softcreation_sales_orders?source_so_id=eq.${eq(targetRow.id)}`, 'PATCH', {
        notes: so.note ? `${so.note} | ${courierNote}` : courierNote
      });
    } catch (_) {}

    return respond({
      ok: true,
      soId: targetRow.id,
      soNo: so.soNo || targetRow.so_no,
      courierCharge,
      courierName: so.courierName || '',
      trackingNo: so.courierTrackingNo || '',
      itemTotal: Number(so.total || 0),
      grandTotal: Number(so.total || 0) + courierCharge
    });
  }

  if (action === 'track_citypak') {
    const user = await authenticate(req);
    const reqApiKey = req.headers.get('apikey') || '';
    if (!user && reqApiKey.length <= 20) return fail('Authorization required', 401);

    const trk = String(body.trackingNumber || body.tracking_number || body.trk || '').trim();
    if (!trk) return fail('Tracking number required');

    const citypakToken = '221-60252326-64f3-4eaa-a947-38905873e0c8';
    const citypakBase = 'https://staging.citypak.lk/client_panel_api/v1';

    let currentStatus = '';
    let reference = '';
    let receivedBy = '';
    const milestones: any[] = [];

    try {
      const webResp = await fetch(
        'https://track.citypak.lk/track?tracking_number=' + encodeURIComponent(trk),
        {
          headers: {
            Accept: 'text/html,application/xhtml+xml',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
          }
        }
      );
      if (webResp.ok) {
        const html = await webResp.text();
        if (
          !html.includes('Invalid Tracking Number') &&
          !html.includes('must be at least 4 characters') &&
          html.includes('tracking_table')
        ) {
          const stM = html.match(/id=["']single-label-status["'][^>]*>([^<]+)<\/span>/i);
          if (stM?.[1]) currentStatus = stM[1].trim().toUpperCase();
          const refM = html.match(/REFERENCE:\s*([^<]+)/i);
          if (refM?.[1]) reference = refM[1].trim();
          const recM = html.match(/id=["']pod-receiver-name["'][^>]*>([^<]+)<\/h5>/i);
          if (recM?.[1]) receivedBy = recM[1].trim();

          const tbodyM = html.match(/<tbody[^>]*>([\s\S]*?)<\/tbody>/i);
          if (tbodyM?.[1]) {
            const trMatches = [...tbodyM[1].matchAll(/<tr[^>]*>([\s\S]*?)<\/tr>/gi)];
            const rows: string[][] = [];
            for (const tr of trMatches) {
              const tdMatches = [...(tr[1] || '').matchAll(/<td[^>]*>([\s\S]*?)<\/td>/gi)];
              const cols = tdMatches.map(td =>
                String(td[1] || '').replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim()
              );
              if (cols.length >= 4) rows.push(cols);
            }
            const rev = rows.reverse();
            for (let i = 0; i < rev.length; i++) {
              const r = rev[i];
              milestones.push({
                title: r[2].toUpperCase(),
                subtitle: r[3] ? `Location: ${r[3]}` : 'Checkpoint scan recorded',
                timestamp: `${r[0]} • ${r[1]}`,
                location: r[3],
                isCurrent: i === 0
              });
            }
          }
        }
      }
    } catch (err) {
      console.warn('CityPak web lookup warning:', err);
    }

    if (!milestones.length) {
      try {
        const apiResp = await fetch(
          `${citypakBase}/tracking-history/show?tracking_number=${encodeURIComponent(trk)}`,
          {
            headers: {
              Authorization: 'Bearer ' + citypakToken,
              Accept: 'application/json',
              'User-Agent': 'OrdexaCourierTracker/1.0'
            }
          }
        );
        if (apiResp.ok) {
          const decoded: any = await apiResp.json().catch(() => null);
          const hist = decoded?.data?.tracking_history;
          if (decoded?.status === 'success' && Array.isArray(hist) && hist.length > 0) {
            for (let i = 0; i < hist.length; i++) {
              const item = hist[i] || {};
              const statusType = String(item?.tracking_status_type?.type || 'Checkpoint');
              const facility = String(item?.facility?.name || 'Citypak Hub');
              const dt = String(item?.action_datetime || '').trim();
              const remarks = String(item?.remarks || item?.category_code || '').trim();
              milestones.push({
                title: statusType.toUpperCase(),
                subtitle: remarks || 'Package scanned at facility',
                timestamp: dt,
                location: facility,
                isCurrent: i === 0
              });
            }
          }
        }
      } catch (err) {
        console.warn('CityPak API lookup warning:', err);
      }
    }

    if (!currentStatus) {
      currentStatus = milestones.length ? milestones[0].title : 'Awaiting Scan';
    }

    return respond({
      ok: true,
      trackingNumber: trk,
      currentStatus,
      reference,
      receivedBy,
      milestones
    });
  }

  const user = await authenticate(req);
  if (!user) return fail('Session invalid or permission revoked', 401);

  if (action === 'me') {
    const { customers, isIntroUser } = await docsFor(user);
    const [priceCategories, devices, supplies, pricing] = await Promise.all([
      allowedPriceCategoriesFor(user),
      fetchDevices(),
      fetchSupplies(),
      fetchPricingSettings()
    ]);
    return respond({
      user: publicUser(user, isIntroUser || customers.length > 0),
      priceCategories,
      devices,
      supplies,
      pricing
    });
  }

  if (action === 'price_categories') {
    const [priceCategories, pricing] = await Promise.all([
      allowedPriceCategoriesFor(user),
      fetchPricingSettings()
    ]);
    return respond({ priceCategories, pricing });
  }

  if (action === 'devices') {
    const devices = await fetchDevices();
    return respond({ devices });
  }

  if (action === 'supplies') {
    const supplies = await fetchSupplies();
    return respond({ supplies });
  }

  if (action === 'logout') {
    const token = req.headers.get('authorization')!.substring(7);
    try {
      await db('spgs_mobile_sessions?token_hash=eq.' + eq(await digest(token)), 'PATCH', {
        revoked_at: new Date().toISOString()
      });
    } catch (_) { }
    return respond({ ok: true });
  }

  if (action === 'customers') {
    const { customers } = await docsFor(user);
    return respond({ customers });
  }

  if (action === 'erp_search') {
    const q = norm(body.query || '');
    const { allCustomers } = await docsFor(user);
    const filtered = !q ? allCustomers : allCustomers.filter((c: any) => norm(c.name).includes(q) || norm(c.phone).includes(q));
    const customers = filtered.slice(0, 50).map((c: any) => ({
      id: c.id,
      name: c.name,
      phone: c.phone || '',
      address: c.delivery || c.address || ''
    }));
    return respond({ customers });
  }

  if (action === 'prices') {
    const { eligible, allowed, docs, allCustomers } = await docsFor(user);
    const customerId = String(body.customerId || '');
    const isAllowed = user.role === 'admin' || allowed.has(customerId);
    if (!isAllowed) return fail('Customer not authorized', 403);
    const matchedCust = allCustomers.find((c: any) => String(c.id) === customerId);
    const imageMap = await fetchItemImageMap();
    const available = priceItems(eligible, customerId, docs, matchedCust?.name || String(body.customerName || ''), imageMap);
    return respond({ items: available });
  }

  if (action === 'upload_attachment') {
    const kind = String(body.kind || 'po');
    const fileName = String(body.fileName || 'file');
    const base64 = String(body.contentBase64 || '');
    if (!base64) return fail('No file content provided');
    const bucket = (kind === 'invoice')
      ? 'sales-order-invoice-pdfs'
      : (kind === 'receipt' || kind === 'payment_receipt')
        ? 'sales-order-payment-receipts'
        : 'sales-order-po-files';
    const ext = (fileName.split('.').pop() || 'bin').toLowerCase();
    const cleanName = fileName.replace(/[^\w.-]+/g, '_');
    const path = (kind === 'receipt' || kind === 'payment_receipt')
      ? `receipts/${Date.now()}_${crypto.randomUUID().slice(0, 8)}_${cleanName}`
      : `${Date.now()}_${crypto.randomUUID().slice(0, 8)}_${cleanName}`;
    try {
      const binary = Uint8Array.from(atob(base64), c => c.charCodeAt(0));
      const mime = ext === 'pdf'
        ? 'application/pdf'
        : ext.match(/(jpe?g|png|webp|gif)/)
          ? `image/${ext === 'jpg' ? 'jpeg' : ext}`
          : 'application/octet-stream';
      await fetch(`${url}/storage/v1/object/${bucket}/${encodeURIComponent(path)}`, {
        method: 'POST',
        headers: {
          apikey: secret,
          Authorization: 'Bearer ' + secret,
          'Content-Type': mime
        },
        body: binary
      });
      const publicUrl = `${url}/storage/v1/object/public/${bucket}/${encodeURIComponent(path)}`;
      return respond({
        ok: true,
        attachment: {
          id: id('rcpt'),
          path,
          name: fileName,
          fileName,
          bucket,
          size: binary.length,
          bytes: binary.length,
          mime,
          publicUrl,
          note: String(body.note || ''),
          uploadedAt: new Date().toISOString(),
          uploadedBy: user.display || user.username || 'User',
          uploadedByUsername: user.username || ''
        }
      });
    } catch (e: any) {
      return fail('Upload failed: ' + (e?.message || e));
    }
  }

  if (action === 'attachment_url') {
    let bucket = String(body.bucket || '');
    let path = String(body.path || '');
    const orderId = String(body.orderId || '');
    const kind = String(body.kind || '');
    const receiptIndex = Number(body.receiptIndex || 0);

    if (orderId && (!bucket || !path)) {
      try {
        const rows = await db(`spgs_sales_orders?workspace=eq.${eq(workspace)}&id=eq.${eq(orderId)}&select=payload&limit=1`);
        const payload = rows[0]?.payload || {};
        if (kind === 'receipt' || kind === 'payment_receipt') {
          const list = Array.isArray(payload.receiptAttachments) && payload.receiptAttachments.length > 0
            ? payload.receiptAttachments
            : (payload.receiptAttachment ? [payload.receiptAttachment] : []);
          const r = list[receiptIndex] || list[0];
          bucket = r?.bucket || 'sales-order-payment-receipts';
          path = r?.path || r?.file_path || '';
        } else if (kind === 'invoice') {
          bucket = payload.invoiceAttachment?.bucket || 'sales-order-invoice-pdfs';
          path = payload.invoiceAttachment?.path || '';
        } else {
          bucket = payload.poAttachment?.bucket || 'sales-order-po-files';
          path = payload.poAttachment?.path || '';
        }
      } catch (err) {
        console.warn('Attachment lookup warning:', err);
      }
    }

    if (!bucket || !path) return fail('Bucket and path required');
    const publicUrl = `${url}/storage/v1/object/public/${bucket}/${encodeURIComponent(path)}`;
    try {
      const r = await fetch(`${url}/storage/v1/object/sign/${bucket}/${encodeURIComponent(path)}`, {
        method: 'POST',
        headers: {
          apikey: secret,
          Authorization: 'Bearer ' + secret,
          'Content-Type': 'application/json'
        },
        body: JSON.stringify({ expiresIn: 3600 })
      });
      const data = await r.json();
      const signedUrl = data.signedURL ? `${url}/storage/v1${data.signedURL}` : publicUrl;
      return respond({ ok: true, signedUrl, url: signedUrl, publicUrl });
    } catch (e: any) {
      return respond({ ok: true, signedUrl: publicUrl, url: publicUrl, publicUrl });
    }
  }

  if (action === 'submit_order') {
    const { eligible, customers, docs, allowed } = await docsFor(user);
    const customerId = String(body.customerId || '');
    const isAllowed = user.role === 'admin' || allowed.has(customerId);
    const customer = customers.find((c: any) => c.id === customerId);
    if (!isAllowed || !customer) return fail('Customer not authorized', 403);
    const available = priceItems(eligible, customerId, docs);

    const input = Array.isArray(body.lines) ? body.lines : [];
    if (!input.length || input.length > 100) return fail('Enter between 1 and 100 product lines');
    const seen = new Set<string>();
    const lines: any[] = [];
    for (const entry of input) {
      const key = String(entry.key || ''),
        qty = Number(entry.qty);
      const item = available.find((p: any) => p.key === key);
      if (!item || seen.has(key) || !Number.isInteger(qty) || qty < 1 || qty > 100000) {
        return fail('Invalid product or quantity');
      }
      seen.add(key);
      lines.push({ ...item, qty, use: true });
    }

    const rawDeliveries = Array.isArray(body.deliveries) && body.deliveries.length > 0 ? body.deliveries : null;
    const primaryRaw = rawDeliveries ? rawDeliveries[0] : null;
    const recipient = String(primaryRaw?.name || body.recipient || '').trim();
    const phone = String(primaryRaw?.contact1 || body.phone || '').trim();
    const address = String(
      primaryRaw?.line1 ? `${primaryRaw.line1}${primaryRaw.line2 ? ', ' + primaryRaw.line2 : ''}` : body.address || ''
    ).trim();

    if (!recipient || !phone || !address) return fail('Delivery recipient, contact and address required');

    const deliveries = rawDeliveries
      ? rawDeliveries.map((d: any, idx: number) => ({
        id: id('sodel'),
        sequence: idx + 1,
        primary: idx === 0,
        name: String(d.name || ''),
        line1: String(d.line1 || ''),
        line2: String(d.line2 || ''),
        contact1: String(d.contact1 || ''),
        contact2: String(d.contact2 || ''),
        allocations: Array.isArray(d.allocations) ? d.allocations : []
      }))
      : [
        {
          id: id('sodel'),
          sequence: 1,
          primary: true,
          name: recipient,
          line1: address,
          line2: '',
          contact1: phone,
          contact2: '',
          allocations: lines.map((l, i) => ({ lineKey: l.key, lineIndex: i, qty: l.qty }))
        }
      ];

    const now = new Date().toISOString();
    const soId = id('so_mobile');
    const ymd = now.slice(0, 10).replace(/-/g, '');
    let nextSeq = 1;
    try {
      const existingRows = await db(
        `spgs_sales_orders?workspace=eq.${eq(workspace)}&so_no=like.${eq(`SC/MSO/${ymd}/*`)}&select=so_no&limit=500`
      );
      let maxSeq = 0;
      for (const r of Array.isArray(existingRows) ? existingRows : []) {
        const s = String(r?.so_no || '');
        const last = s.split('/').pop() || '';
        if (/^\d{1,5}$/.test(last)) {
          const n = Number(last);
          if (n > maxSeq) maxSeq = n;
        }
      }
      nextSeq = maxSeq + 1;
    } catch (_) {
      nextSeq = (Date.now() % 9000) + 1000;
    }
    const soNo = `SC/MSO/${ymd}/${String(nextSeq).padStart(3, '0')}`;
    const piIds = [...new Set(lines.map(l => l.sourcePIId))];
    const piSerials = [...new Set(lines.map(l => l.sourcePISerial).filter(Boolean))];
    const total = lines.reduce((s, l) => s + l.price * l.qty, 0);

    let receiptAttachments: any[] = [];
    if (Array.isArray(body.receiptAttachments) && body.receiptAttachments.length > 0) {
      receiptAttachments = body.receiptAttachments;
    } else if (body.receiptAttachment && typeof body.receiptAttachment === 'object') {
      receiptAttachments = [body.receiptAttachment];
    }

    if (body.receiptBase64 && typeof body.receiptBase64 === 'string') {
      try {
        const rName = String(body.receiptFileName || 'receipt.png');
        const rExt = (rName.split('.').pop() || 'png').toLowerCase();
        const rBinary = Uint8Array.from(atob(body.receiptBase64), c => c.charCodeAt(0));
        const rCleanName = rName.replace(/[^\w.-]+/g, '_');
        const rPath = `receipts/${soId}/${Date.now()}_${crypto.randomUUID().slice(0, 8)}_${rCleanName}`;
        const rMime = rExt === 'pdf' ? 'application/pdf' : `image/${rExt === 'jpg' ? 'jpeg' : rExt}`;
        await fetch(`${url}/storage/v1/object/sales-order-payment-receipts/${encodeURIComponent(rPath)}`, {
          method: 'POST',
          headers: { apikey: secret, Authorization: 'Bearer ' + secret, 'Content-Type': rMime },
          body: rBinary
        });
        const rPublicUrl = `${url}/storage/v1/object/public/sales-order-payment-receipts/${encodeURIComponent(rPath)}`;
        const rObj = {
          id: id('rcpt'),
          soId,
          storage: 'supabase',
          bucket: 'sales-order-payment-receipts',
          path: rPath,
          fileName: rName,
          mime: rMime,
          bytes: rBinary.length,
          publicUrl: rPublicUrl,
          note: String(body.receiptNote || ''),
          uploadedAt: now,
          uploadedBy: user.display || user.username || 'User',
          uploadedByUsername: user.username || ''
        };
        receiptAttachments.push(rObj);
      } catch (err) {
        console.warn('Inline receipt upload warning:', err);
      }
    }

    const so: Record<string, any> = {
      id: soId,
      soNo,
      date: String(body.date || now.slice(0, 10)),
      needDate: String(body.needDate || ''),
      customerRef: String(body.customerRef || ''),
      poAttachment: body.poAttachment || null,
      invoiceAttachment: body.invoiceAttachment || null,
      receiptAttachment: receiptAttachments[0] || null,
      receiptAttachments,
      customerId,
      customerName: customer.name,
      customerPhone: customer.phone,
      sourcePIId: piIds[0],
      sourcePISerial: piSerials.length === 1 ? piSerials[0] : `${piSerials.length} Approved PIs`,
      sourcePIIds: piIds,
      sourcePISerials: piSerials,
      method: 'Direct delivery to dealer customers',
      shipTo: { name: recipient, phone, address, map: '' },
      deliveries,
      note: String(body.note || ''),
      lines: lines.map(({ key, fingerprint, customerId, ...rest }) => rest),
      total,
      ownerUser: user.username,
      ownerDisplay: user.display,
      portalSource: 'Approved Prices',
      portalSalesOrder: true,
      status: 'Confirmed',
      erpStatus: 'Pending ERP Sync',
      erpSONo: '',
      erpMessage: '',
      createdAt: now,
      updatedAt: now,
      history: [{ action: 'Created from Mobile Approved Prices Portal', by: user.display, username: user.username, at: now }]
    };

    // Build Stores Thermal Receipt Payload matching desktop SPGS (36-stores-printing-extension.js)
    const storesLines = lines.map((l: any, i: number) => ({
      line_index: i,
      source_item_id: String(l.itemId || ''),
      description: String(l.desc || 'Item'),
      size_label: String(l.size || ''),
      material: String(l.material || ''),
      layout: String(l.layout || ''),
      pcs_per_roll: l.pcs === '' || l.pcs == null ? null : Number(l.pcs),
      qty: Number(l.qty || 0),
      unit: String(l.unit || 'Rolls'),
      unit_price: Number(l.price || 0),
      source_pi_id: String(l.sourcePIId || ''),
      source_pi_serial: String(l.sourcePISerial || ''),
      source_quote_id: String(l.sourceQuoteId || ''),
      source_quote_serial: String(l.sourceQuoteSerial || '')
    }));

    const storesDeliveries = deliveries.map((d: any, di: number) => ({
      sequence: Number(d.sequence || di + 1),
      primary: typeof d.primary === 'boolean' ? d.primary : di === 0,
      name: String(d.name || customer.name),
      line1: String(d.line1 || ''),
      line2: String(d.line2 || ''),
      contact1: String(d.contact1 || ''),
      contact2: String(d.contact2 || ''),
      allocations: (d.allocations || []).map((a: any) => ({
        line_index: Number(a.lineIndex ?? a.line_index ?? 0),
        qty: Number(a.qty || 0)
      })).filter((a: any) => Number.isInteger(a.line_index) && a.line_index >= 0 && a.qty > 0)
    })).filter((d: any) => d.allocations.length > 0);

    const storesPayload = {
      source_so_id: String(soId),
      sales_order_no: String(soNo),
      order_date: String(so.date),
      required_date: String(so.needDate || ''),
      customer_ref: String(so.customerRef || ''),
      delivery_method: String(so.method || ''),
      parent_customer: {
        id: String(customerId),
        name: String(customer.name),
        phone: String(customer.phone || '')
      },
      source_pi_ids: piIds,
      source_pi_serials: piSerials,
      notes: String(so.note || ''),
      order_total: Number(total),
      user: {
        display_name: String(user.display || user.username),
        username: String(user.username)
      },
      lines: storesLines,
      deliveries: storesDeliveries
    };

    let storesPrintResult: any = null;
    try {
      // Direct call to SPGS stores printing RPC to enqueue thermal receipt immediately
      storesPrintResult = await db('rpc/softcreation_upsert_sales_order', 'POST', {
        p_payload: storesPayload
      });
    } catch (printErr) {
      console.error('Stores thermal receipt print queue error:', printErr);
    }

    if (storesPrintResult) {
      so.storesPrintV1072 = {
        status: 'synced',
        salesOrderDbId: storesPrintResult.sales_order_id || '',
        salesOrderNo: storesPrintResult.sales_order_no || soNo,
        parentCustomerName: storesPrintResult.parent_customer_name || customer.name,
        deliveries: Array.isArray(storesPrintResult.deliveries) ? storesPrintResult.deliveries : [],
        printEnqueued: Boolean(storesPrintResult.print_enqueued),
        created: Boolean(storesPrintResult.created),
        changed: Boolean(storesPrintResult.changed),
        error: '',
        lastSyncAt: now
      };
    }

    await db('spgs_sales_orders', 'POST', {
      workspace,
      id: soId,
      so_no: soNo,
      customer_name: customer.name,
      erp_status: 'Pending ERP Sync',
      owner_user: user.username,
      payload: so,
      updated_at: now
    });

    for (const r of receiptAttachments) {
      try {
        await db('spgs_sales_order_receipts', 'POST', {
          id: r.id || id('rcpt'),
          so_id: soId,
          so_no: soNo,
          file_name: r.fileName || r.name || 'Receipt',
          file_path: r.path || '',
          bucket: r.bucket || 'sales-order-payment-receipts',
          mime_type: r.mime || r.mime_type || '',
          file_bytes: Number(r.bytes || r.size || 0),
          public_url: r.publicUrl || r.public_url || '',
          note: r.note || '',
          attached_by: r.uploadedBy || user.display || user.username,
          attached_by_username: r.uploadedByUsername || user.username,
          created_at: now
        });
      } catch (err) {
        console.warn('spgs_sales_order_receipts insert notice:', err);
      }
    }

    return respond({
      ok: true,
      soNo,
      id: soId,
      total,
      printEnqueued: Boolean(storesPrintResult?.print_enqueued)
    });
  }

  if (action === 'attach_order_receipt') {
    const soId = String(body.orderId || body.soId || '');
    if (!soId) return fail('Sales order ID is required');

    const fileName = String(body.fileName || 'Payment Receipt');
    const base64 = String(body.contentBase64 || '');
    const note = String(body.note || '').trim();
    if (!base64) return fail('No receipt file content provided');

    const rows = await db(`spgs_sales_orders?workspace=eq.${eq(workspace)}&id=eq.${eq(soId)}&select=payload,owner_user&limit=1`);
    if (!rows.length) return fail('Sales order not found', 404);
    const so = rows[0].payload || {};
    const owner = String(rows[0].owner_user || so.ownerUser || '').toLowerCase();
    const { allowed } = await docsFor(user);
    const custId = String(so.customerId || '');
    if (user.role !== 'admin' && owner !== String(user.username).toLowerCase() && !allowed.has(custId)) {
      return fail('Not authorized to attach receipt to this order', 403);
    }

    const ext = (fileName.split('.').pop() || 'png').toLowerCase();
    const cleanName = fileName.replace(/[^\w.-]+/g, '_');
    const nonce = crypto.randomUUID().slice(0, 8);
    const path = `receipts/${soId}/${Date.now()}_${nonce}_${cleanName}`;
    const mime = ext === 'pdf'
      ? 'application/pdf'
      : ext.match(/(jpe?g|png|webp|gif)/)
        ? `image/${ext === 'jpg' ? 'jpeg' : ext}`
        : 'application/octet-stream';

    const binary = Uint8Array.from(atob(base64), c => c.charCodeAt(0));
    await fetch(`${url}/storage/v1/object/sales-order-payment-receipts/${encodeURIComponent(path)}`, {
      method: 'POST',
      headers: {
        apikey: secret,
        Authorization: 'Bearer ' + secret,
        'Content-Type': mime
      },
      body: binary
    });

    const publicUrl = `${url}/storage/v1/object/public/sales-order-payment-receipts/${encodeURIComponent(path)}`;
    const now = new Date().toISOString();
    const receiptObj = {
      id: id('rcpt'),
      soId,
      storage: 'supabase',
      bucket: 'sales-order-payment-receipts',
      path,
      fileName,
      mime,
      bytes: binary.length,
      publicUrl,
      note,
      uploadedAt: now,
      uploadedBy: user.display || user.username || 'User',
      uploadedByUsername: user.username || ''
    };

    try {
      await db('spgs_sales_order_receipts', 'POST', {
        id: receiptObj.id,
        so_id: soId,
        so_no: so.soNo || '',
        file_name: receiptObj.fileName,
        file_path: receiptObj.path,
        bucket: receiptObj.bucket,
        mime_type: receiptObj.mime,
        file_bytes: receiptObj.bytes,
        public_url: receiptObj.publicUrl,
        note: receiptObj.note,
        attached_by: receiptObj.uploadedBy,
        attached_by_username: receiptObj.uploadedByUsername,
        created_at: now
      });
    } catch (err) {
      console.warn('spgs_sales_order_receipts insert notice:', err);
    }

    const existingList = Array.isArray(so.receiptAttachments) && so.receiptAttachments.length > 0
      ? so.receiptAttachments
      : (so.receiptAttachment ? [so.receiptAttachment] : []);
    const updatedList = [...existingList, receiptObj];
    so.receiptAttachments = updatedList;
    so.receiptAttachment = receiptObj;
    so.updatedAt = now;
    so.history = Array.isArray(so.history) ? so.history : [];
    so.history.push({
      action: 'Payment Receipt Attached',
      by: user.display || user.username,
      username: user.username,
      at: now,
      note: `Receipt: ${receiptObj.fileName}${note ? ' (' + note + ')' : ''}`
    });

    await db(`spgs_sales_orders?workspace=eq.${eq(workspace)}&id=eq.${eq(soId)}`, 'PATCH', {
      payload: so,
      updated_at: now
    });

    return respond({
      ok: true,
      receipt: receiptObj,
      receiptAttachments: updatedList
    });
  }

  if (action === 'record_payment') {
    const customerId = String(body.customerId || '').trim();
    const customerName = String(body.customerName || '').trim();
    const amount = Number(body.amount || 0);
    if (!(amount > 0)) return fail('Valid receipt amount is required');

    const rawLinked = Array.isArray(body.linkedOrders) ? body.linkedOrders : [];
    if (!rawLinked.length) return fail('At least one order must be linked to this receipt');

    const totalAllocated = rawLinked.reduce((s: number, o: any) => s + (Number(o.allocatedAmount) || 0), 0);
    if (totalAllocated > amount + 0.01) {
      return fail(`Total allocated amount (LKR ${totalAllocated.toFixed(2)}) cannot exceed receipt amount (LKR ${amount.toFixed(2)})`);
    }

    const fileName = String(body.fileName || 'Payment_Receipt.jpg');
    const base64 = String(body.contentBase64 || '');
    const note = String(body.note || '').trim();
    if (!base64) return fail('Receipt image or file content is required');

    const ext = (fileName.split('.').pop() || 'png').toLowerCase();
    const cleanName = fileName.replace(/[^\w.-]+/g, '_');
    const nonce = crypto.randomUUID().slice(0, 8);
    const path = `payments/${customerId || 'cust'}/${Date.now()}_${nonce}_${cleanName}`;
    const mime = ext === 'pdf'
      ? 'application/pdf'
      : ext.match(/(jpe?g|png|webp|gif)/)
        ? `image/${ext === 'jpg' ? 'jpeg' : ext}`
        : 'application/octet-stream';

    const binary = Uint8Array.from(atob(base64), c => c.charCodeAt(0));
    await fetch(`${url}/storage/v1/object/sales-order-payment-receipts/${encodeURIComponent(path)}`, {
      method: 'POST',
      headers: {
        apikey: secret,
        Authorization: 'Bearer ' + secret,
        'Content-Type': mime
      },
      body: binary
    });

    const publicUrl = `${url}/storage/v1/object/public/sales-order-payment-receipts/${encodeURIComponent(path)}`;
    const now = new Date().toISOString();
    const receiptObj = {
      id: id('rcpt'),
      storage: 'supabase',
      bucket: 'sales-order-payment-receipts',
      path,
      fileName,
      mime,
      bytes: binary.length,
      publicUrl,
      note,
      uploadedAt: now,
      uploadedBy: user.display || user.username || 'User',
      uploadedByUsername: user.username || ''
    };

    const paymentId = id('pay');
    const paymentNo = `PAY-${now.slice(0, 10).replace(/-/g, '')}-${crypto.randomUUID().slice(0, 4).toUpperCase()}`;

    const linkedOrdersClean = rawLinked.map((o: any) => ({
      orderId: String(o.orderId || o.id || ''),
      soNo: String(o.soNo || ''),
      allocatedAmount: Number(o.allocatedAmount || 0),
      orderTotal: Number(o.orderTotal || 0)
    }));

    const paymentRecord = {
      id: paymentId,
      workspace,
      payment_no: paymentNo,
      customer_id: customerId,
      customer_name: customerName,
      amount,
      date: now.slice(0, 10),
      receipt_file: receiptObj,
      linked_orders: linkedOrdersClean,
      note,
      created_by: user.display || user.username || 'User',
      created_by_username: user.username || '',
      created_at: now,
      updated_at: now
    };

    try {
      await db('spgs_payments', 'POST', paymentRecord);
    } catch (e) {
      console.warn('spgs_payments insert warning:', e);
    }

    for (const link of linkedOrdersClean) {
      if (!link.orderId) continue;
      try {
        const orderRows = await db(`spgs_sales_orders?workspace=eq.${eq(workspace)}&id=eq.${eq(link.orderId)}&select=payload&limit=1`);
        if (orderRows.length) {
          const so = orderRows[0].payload || {};
          const existingList = Array.isArray(so.receiptAttachments) && so.receiptAttachments.length > 0
            ? so.receiptAttachments
            : (so.receiptAttachment ? [so.receiptAttachment] : []);

          const orderReceipt = {
            ...receiptObj,
            allocatedAmount: link.allocatedAmount,
            paymentNo,
            paymentId
          };

          so.receiptAttachments = [...existingList, orderReceipt];
          so.receiptAttachment = orderReceipt;
          so.paidAmount = Math.round(((Number(so.paidAmount) || 0) + Number(link.allocatedAmount)) * 100) / 100;
          so.payments = Array.isArray(so.payments) ? so.payments : [];
          so.payments.push({
            paymentId,
            paymentNo,
            date: now.slice(0, 10),
            allocatedAmount: link.allocatedAmount,
            receipt: receiptObj,
            note
          });
          so.updatedAt = now;
          so.history = Array.isArray(so.history) ? so.history : [];
          so.history.push({
            action: 'Payment Receipt Attached & Allocated',
            by: user.display || user.username,
            username: user.username,
            at: now,
            note: `Payment ${paymentNo}: Allocated LKR ${link.allocatedAmount.toFixed(2)} (${receiptObj.fileName})`
          });

          await db(`spgs_sales_orders?workspace=eq.${eq(workspace)}&id=eq.${eq(link.orderId)}`, 'PATCH', {
            payload: so,
            updated_at: now
          });
        }
      } catch (err) {
        console.error('Error updating linked order:', link.orderId, err);
      }
    }

    return respond({
      ok: true,
      payment: paymentRecord
    });
  }

  if (action === 'payments') {
    const customerId = String(body.customerId || '').trim();
    let query = `spgs_payments?workspace=eq.${eq(workspace)}&order=created_at.desc&limit=100`;
    if (customerId) {
      query = `spgs_payments?workspace=eq.${eq(workspace)}&customer_id=eq.${eq(customerId)}&order=created_at.desc&limit=100`;
    }
    try {
      const rows = await db(query);
      return respond({ ok: true, payments: rows || [] });
    } catch (e: any) {
      console.warn('Fetch payments error or table missing:', e);
      return respond({ ok: true, payments: [] });
    }
  }

  if (action === 'reprint_order') {
    const userRole = String(user.role || '').toLowerCase();
    if (userRole !== 'admin') {
      return fail('Reprint is restricted to admin users', 403);
    }
    const soId = String(body.soId || body.id || '');
    const sequence = Number(body.sequence || 1);
    if (!soId) return fail('Sales Order ID required');

    try {
      const res = await db('rpc/softcreation_reprint_sales_order', 'POST', {
        p_source_so_id: String(soId),
        p_sequence: sequence,
        p_requested_by_name: String(user.display || user.username)
      });
      return respond({ ok: true, result: res });
    } catch (e: any) {
      return fail(`Reprint failed: ${e.message || e}`);
    }
  }

  if (action === 'orders') {
    const customerId = String(body.customerId || '').trim();
    const customerName = String(body.customerName || '').trim().toLowerCase();
    const u = user;
    const { allowed } = await docsFor(u);
    let query = 'spgs_sales_orders?workspace=eq.' + eq(workspace);
    query += '&select=payload&order=updated_at.desc&limit=250';
    const rows = await db(query);
    const filteredRows = rows.filter((r: any) => {
      const p = r.payload || {};
      const pCustId = String(p.customerId || '');
      const pCustName = String(p.customerName || '').trim().toLowerCase();
      const pOwner = String(p.ownerUser || '').toLowerCase();

      // If user is not admin, verify customer is authorized or order belongs to user
      if (u.role !== 'admin' && !allowed.has(pCustId) && pOwner !== String(u.username).toLowerCase()) {
        return false;
      }

      if (customerId || customerName) {
        const idMatches = Boolean(customerId && pCustId && pCustId === customerId);
        const nameMatches = Boolean(customerName && pCustName && (pCustName === customerName || pCustName.includes(customerName) || customerName.includes(pCustName)));
        return idMatches || nameMatches;
      }
      return true;
    });

    return respond({
      orders: filteredRows.map((r: any) => {
        const p = r.payload || {};
        return {
          id: p.id,
          soNo: p.soNo,
          customerName: p.customerName,
          customerPhone: p.customerPhone,
          customerId: p.customerId,
          total: p.total,
          erpStatus: p.erpStatus,
          erpSONo: p.erpSONo,
          status: p.status || 'Confirmed',
          date: p.date,
          needDate: p.needDate,
          customerRef: p.customerRef,
          note: p.note,
          cancelledAt: p.cancelledAt,
          cancellationReason: p.cancellationReason,
          cancelledBy: p.cancelledBy,
          poAttachment: p.poAttachment,
          invoiceAttachment: p.invoiceAttachment,
          invoiceNo: p.invoiceNo || p.invoice_no || '',
          receiptAttachment: p.receiptAttachment || null,
          receiptAttachments: Array.isArray(p.receiptAttachments) ? p.receiptAttachments : (p.receiptAttachment ? [p.receiptAttachment] : []),
          paidAmount: Number(p.paidAmount || 0),
          payments: Array.isArray(p.payments) ? p.payments : [],
          courierCharge: Number(p.courierCharge || 0),
          courierName: p.courierName || '',
          courierTrackingNo: p.courierTrackingNo || p.trackingNo || '',
          deliveries: p.deliveries || [],
          lines: p.lines || [],
          shipTo: p.shipTo,
          storesPrint: p.storesPrintV1072 || null,
          updatedAt: p.updatedAt,
          createdAt: p.createdAt
        };
      })
    });
  }

  if (action === 'cancel_order') {
    const orderId = String(body.orderId || '');
    const reason = String(body.reason || '').trim();
    if (!orderId) return fail('Order ID required');
    const rows = await db('spgs_sales_orders?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(orderId) + '&select=payload&limit=1');
    if (!rows.length) return fail('Order not found', 404);
    const so = rows[0].payload || {};
    if (user.role !== 'admin' && so.ownerUser !== user.username) {
      return fail('Not authorized to cancel this order', 403);
    }
    if (so.status === 'Cancelled' || so.cancelledAt) {
      return fail('Order is already cancelled', 400);
    }
    if (Number(so.courierCharge || 0) > 0 && user.role !== 'admin') {
      return fail('This order cannot be cancelled because a courier delivery charge has already been assigned and dispatch is in progress.', 400);
    }
    const now = new Date().toISOString();
    so.status = 'Cancelled';
    so.cancelledAt = now;
    so.cancellationReason = reason || 'Cancelled by partner';
    so.cancelledBy = user.username;
    so.updatedAt = now;
    (so.history = so.history || []).push({
      action: 'Order Cancelled from Mobile App',
      by: user.display,
      username: user.username,
      at: now,
      note: reason
    });
    await db('spgs_sales_orders?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(orderId), 'PATCH', {
      erp_status: 'Cancelled',
      payload: so,
      updated_at: now
    });

    let printResult: any = null;
    try {
      printResult = await db('rpc/spgs_cancel_sales_order_and_print', 'POST', {
        p_order_id: String(orderId),
        p_username: String(user.display || user.username || 'Partner App'),
        p_reason: reason || 'Cancelled by customer'
      });
    } catch (printErr) {
      console.warn('spgs_cancel_sales_order_and_print notice:', printErr);
      try {
        await db('rpc/softcreation_cancel_sales_order', 'POST', {
          p_source_so_id: String(orderId),
          p_username: String(user.username || 'admin'),
          p_reason: reason || 'Cancelled by customer'
        });
      } catch (_) {}
    }

    return respond({
      ok: true,
      cancelledAt: now,
      printEnqueued: Boolean(printResult?.print_jobs_queued)
    });
  }

  if (action === 'requests') {
    const customerId = String(body.customerId || '').trim();
    const customerName = String(body.customerName || '').trim().toLowerCase();
    const u = user;
    const { allowed } = await docsFor(u);
    let query = 'spgs_quote_requests?workspace=eq.' + eq(workspace);
    query += '&select=payload,request_no,status&order=updated_at.desc&limit=250';
    const rows = await db(query);
    const filteredRows = rows.filter((r: any) => {
      const p = r.payload || {};
      const pCustId = String(p.customerId || p.customer?.id || '');
      const pCustName = String(p.customerName || p.customer?.name || '').trim().toLowerCase();
      const pRequester = String(p.requester || r.requester || '').toLowerCase();

      if (u.role !== 'admin' && !allowed.has(pCustId) && pRequester !== String(u.username).toLowerCase()) {
        return false;
      }

      if (customerId || customerName) {
        const idMatches = Boolean(customerId && pCustId && pCustId === customerId);
        const nameMatches = Boolean(customerName && pCustName && (pCustName === customerName || pCustName.includes(customerName) || customerName.includes(pCustName)));
        return idMatches || nameMatches;
      }
      return true;
    });

    return respond({
      requests: filteredRows.map((r: any) => {
        const p = r.payload || {};
        const pCustId = String(p.customerId || p.customer?.id || '');
        const pCustName = String(p.customerName || p.customer?.name || '');
        const pCustPhone = String(p.customerPhone || p.customer?.phone || '');
        const items = Array.isArray(p.lines) ? p.lines : (Array.isArray(p.items) ? p.items : []);
        const desc = p.description || (items.length ? items.map((it: any) => it.desc || it.name || it.item || '').filter(Boolean).join(', ') : '');
        const qty = Number(p.quantity) || (items.length ? items.reduce((s: number, it: any) => s + (Number(it.qty) || 0), 0) : 1);
        return {
          id: p.id || r.id,
          requestNo: r.request_no || p.requestNo || '',
          status: r.status || p.status || 'Pending',
          customerId: pCustId,
          customerName: pCustName,
          customerPhone: pCustPhone,
          category: p.category || 'General',
          specs: p.specs || {},
          items,
          lines: items,
          total: p.total || 0,
          description: desc,
          quantity: qty,
          payMode: p.payMode || 'Credit',
          vatMode: p.vatMode || 'novat',
          customer: p.customer || {},
          separateDelivery: Boolean(p.customer?.separateDelivery || p.separateDelivery),
          note: p.note || p.notes || '',
          date: p.date || p.createdAt || '',
          createdAt: p.createdAt || p.date || '',
          handler: p.handler || ''
        };
      })
    });
  }

  if (action === 'submit_request') {
    const customerId = String(body.customerId || '').trim();
    const customerName = String(body.customerName || '').trim();
    const { allCustomers, allowed } = await docsFor(user);

    if (user.role !== 'admin' && customerId && !allowed.has(customerId)) {
      return fail('Customer not authorized for quotation request', 403);
    }

    const matchedCustomer = allCustomers.find((c: any) => c.id === customerId);

    const desc = String(body.description || '').trim();
    const category = String(body.category || 'Custom Label');
    const inputLines = Array.isArray(body.lines) && body.lines.length > 0 ? body.lines : null;

    let lines: any[] = [];
    if (inputLines) {
      lines = inputLines.map((l: any) => ({
        kind: String(l.kind || 'label'),
        itemId: String(l.itemId || ''),
        desc: String(l.desc || 'ELP'),
        size: String(l.size || ''),
        material: String(l.material || ''),
        layout: String(l.layout || ''),
        pcs: l.pcs != null && l.pcs !== '' ? Number(l.pcs) : '',
        qty: Math.max(1, Number(l.qty || 1)),
        unit: String(l.unit || 'Rolls'),
        price: Number(l.price || 0),
        priceTier: String(l.priceTier || 'Custom Request')
      }));
    } else {
      const qty = Math.max(1, Number(body.quantity || 1));
      lines = [
        {
          kind: category.toLowerCase().includes('device') ? 'device' : 'label',
          itemId: '',
          desc: desc || 'ELP',
          size: String(body.size || ''),
          material: String(body.material || category),
          layout: String(body.layout || ''),
          pcs: body.pcs != null && body.pcs !== '' ? Number(body.pcs) : '',
          qty,
          unit: category.toLowerCase().includes('device') ? 'Units' : 'Rolls',
          price: Number(body.price || 0),
          priceTier: 'Mobile App Request'
        }
      ];
    }

    const now = new Date().toISOString();
    const requestId = id('qreq');
    const requestNo = `BR/QR/${now.slice(0, 10).replace(/-/g, '')}/${crypto.randomUUID().slice(0, 4).toUpperCase()}`;

    const total = Number(body.total) || lines.reduce((s, l) => s + (Number(l.qty) || 0) * (Number(l.price) || 0), 0);
    const separateDelivery = Boolean(body.separateDelivery);

    const customerObj = {
      name: customerName || matchedCustomer?.name || 'Customer',
      phone: String(body.customerPhone || matchedCustomer?.phone || ''),
      email: String(body.customerEmail || matchedCustomer?.email || ''),
      address: String(body.customerAddress || matchedCustomer?.address || matchedCustomer?.delivery || ''),
      delivery: String(body.deliveryAddress || body.customerAddress || matchedCustomer?.delivery || matchedCustomer?.address || ''),
      separateDelivery,
      deliveryCustomerName: separateDelivery ? String(body.deliveryCustomerName || '') : '',
      deliveryLine1: separateDelivery ? String(body.deliveryLine1 || '') : '',
      deliveryLine2: separateDelivery ? String(body.deliveryLine2 || '') : '',
      deliveryContact: separateDelivery ? String(body.deliveryContact || '') : '',
      deliveryContact2: separateDelivery ? String(body.deliveryContact2 || '') : ''
    };

    const rawPay = String(body.payMode || 'credit').trim().toLowerCase();
    const payMode = rawPay === 'cash' ? 'cash' : 'credit';
    const rawVat = String(body.vatMode || 'none').trim().toLowerCase();
    const vatMode = rawVat === 'vat18' ? 'vat18' : 'none';

    const payload = {
      id: requestId,
      requestNo,
      date: now.slice(0, 10),
      status: 'Pending',
      requester: user.username,
      requesterName: user.display || user.username,
      handler: user.quote_handler || 'admin',
      customerId,
      customerName: customerObj.name,
      customer: customerObj,
      payMode,
      vatMode,
      note: String(body.note || ''),
      category,
      specs: asObj(body.specs),
      description: desc || lines.map(l => `${l.desc} ${l.size}`.trim()).join(', '),
      quantity: lines.reduce((s, l) => s + (Number(l.qty) || 0), 0),
      lines,
      total,
      createdAt: now,
      updatedAt: now,
      source: 'SPGS Mobile',
      history: [{ action: 'Request Submitted from Mobile App', by: user.display || user.username, at: now }]
    };

    await db('spgs_quote_requests', 'POST', {
      workspace,
      id: requestId,
      request_no: requestNo,
      status: 'Pending',
      requester: user.username,
      handler: user.quote_handler || 'admin',
      payload,
      updated_at: now
    });

    return respond({ ok: true, requestNo, id: requestId });
  }

  // ------------------------------------------------------------------
  // Sample Requesting (label samples) - users submit, admins track status
  // ------------------------------------------------------------------
  const SAMPLE_STATUSES = ['Pending', 'Noted', 'Processing', 'Sent', 'Completed', 'Rejected', 'Cancelled'];
  const SAMPLE_BUCKET = 'sample-request-voice-notes';
  const sampleIsAdmin = String(user.role || '').toLowerCase() === 'admin';
  const mapSample = (r: any) => ({
    id: r.id,
    requestNo: r.request_no,
    requester: r.requester,
    requesterName: r.requester_display || r.requester,
    customerName: r.customer_name || '',
    labelSize: r.label_size || '',
    pcsPerRoll: r.pcs_per_roll ?? null,
    rolls: r.rolls ?? 1,
    material: r.material || '',
    layout: r.layout || '',
    notes: r.notes || '',
    hasVoice: Boolean(r.voice_path),
    voiceDurationSec: r.voice_duration_sec || 0,
    status: r.status || 'Pending',
    adminNote: r.admin_note || '',
    history: Array.isArray(r.history) ? r.history : [],
    createdAt: r.created_at,
    updatedAt: r.updated_at
  });
  const sampleSelect = 'id,request_no,requester,requester_display,customer_name,label_size,pcs_per_roll,rolls,material,layout,notes,voice_path,voice_duration_sec,status,admin_note,history,created_at,updated_at';
  const mapSampleMsg = (m: any) => ({
    id: m.id,
    requestId: m.request_id,
    sender: m.sender,
    senderName: m.sender_display || m.sender,
    senderRole: m.sender_role || 'user',
    type: m.message_type || 'text',
    body: m.body || '',
    hasVoice: Boolean(m.voice_path),
    voiceDurationSec: m.voice_duration_sec || 0,
    createdAt: m.created_at
  });
  const uploadSampleVoice = async (voiceBase64: string, voiceFileName: string): Promise<string> => {
    if (voiceBase64.length > 8_000_000) throw new Error('Voice note is too large (max ~5 MB)');
    const ext = (String(voiceFileName || 'voice.m4a').split('.').pop() || 'm4a').toLowerCase().replace(/[^a-z0-9]/g, '') || 'm4a';
    const vPath = `${String(user.username).replace(/[^\w.-]+/g, '_')}/${Date.now()}_${crypto.randomUUID().slice(0, 8)}.${ext}`;
    const mime = ext === 'mp3' ? 'audio/mpeg' : ext === 'wav' ? 'audio/wav' : ext === 'ogg' || ext === 'opus' ? 'audio/ogg' : ext === 'aac' ? 'audio/aac' : 'audio/mp4';
    const binary = Uint8Array.from(atob(voiceBase64), c => c.charCodeAt(0));
    const up = await fetch(`${url}/storage/v1/object/${SAMPLE_BUCKET}/${vPath.split('/').map(encodeURIComponent).join('/')}`, {
      method: 'POST',
      headers: { apikey: secret, Authorization: 'Bearer ' + secret, 'Content-Type': mime },
      body: binary
    });
    if (!up.ok) throw new Error('Voice upload failed: ' + (await up.text()).slice(0, 120));
    return vPath;
  };
  const countPendingSamples = async (): Promise<number> => {
    if (!sampleIsAdmin) return 0;
    try {
      const pRows = await db('spgs_sample_requests?workspace=eq.' + eq(workspace) + '&status=eq.Pending&select=id&limit=500');
      return Array.isArray(pRows) ? pRows.length : 0;
    } catch (_) {
      return 0;
    }
  };

  if (action === 'sample_pending_count') {
    const pendingCount = await countPendingSamples();
    return respond({ ok: true, pendingCount });
  }

  if (action === 'sample_requests') {
    const pageSize = Math.min(Math.max(Number(body.pageSize) || 10, 1), 50);
    const page = Math.max(Number(body.page) || 0, 0);
    let q = 'spgs_sample_requests?workspace=eq.' + eq(workspace) + '&select=' + sampleSelect;
    if (!sampleIsAdmin) q += '&requester=eq.' + eq(String(user.username));
    const st = String(body.status || '').trim();
    if (st && SAMPLE_STATUSES.includes(st)) q += '&status=eq.' + eq(st);
    const term = String(body.search || '').trim().replace(/[(),*]/g, ' ');
    if (term) {
      q += '&or=(' + ['request_no', 'customer_name', 'label_size', 'requester', 'notes']
        .map(c => `${c}.ilike.*${term}*`).join(',') + ')';
    }
    // Latest updated on top; fetch one extra row to know whether another page exists.
    q += '&order=updated_at.desc,id.desc&limit=' + (pageSize + 1) + '&offset=' + (page * pageSize);
    const [rows, pendingCount] = await Promise.all([db(q), countPendingSamples()]);

    let systemOptions: Record<string, any> | undefined;
    if (body.includeOptions === true) {
      try {
        const [pricingCfg, itemRows] = await Promise.all([
          fetchPricingSettings(),
          db('spgs_entities?workspace=eq.' + eq(workspace) + '&entity_type=eq.items&select=payload&limit=1000')
        ]);
        const materialSet = new Set<string>(Object.keys(asObj(pricingCfg.materialRates)));
        const upsSet = new Set<number>([1, 2, 3, 4]);
        const pcsSet = new Set<number>();
        const sizeMap = new Map<string, any>();

        for (const r of (itemRows || [])) {
          const p = asObj(r.payload);
          const rawSize = String(p.size || '').trim();
          const mat = String(p.material || '').trim();
          const rawLayout = String(p.layout || '').trim();
          const pcsNum = Math.floor(Number(p.pcs || p.pcsPerRoll || 0));
          if (mat) materialSet.add(mat);
          if (pcsNum > 0) pcsSet.add(pcsNum);
          const upMatch = rawLayout.match(/(\d+)/);
          const upNum = upMatch ? Math.floor(Number(upMatch[1])) : (Math.floor(Number(p.ups || 0)) || 0);
          if (upNum > 0 && upNum <= 12) upsSet.add(upNum);

          const dimMatch = rawSize.match(/(\d+(?:\.\d+)?)\s*(?:mm)?\s*[xX×]\s*(\d+(?:\.\d+)?)/);
          const w = dimMatch ? Number(dimMatch[1]) : Number(p.width || 0);
          const h = dimMatch ? Number(dimMatch[2]) : Number(p.height || 0);
          const sizeLabel = (w > 0 && h > 0)
            ? `${Number.isInteger(w) ? w : w}mm x ${Number.isInteger(h) ? h : h}mm`
            : rawSize;
          if (sizeLabel) {
            const key = sizeLabel.toLowerCase();
            if (!sizeMap.has(key)) {
              sizeMap.set(key, {
                size: sizeLabel,
                width: w > 0 ? w : null,
                height: h > 0 ? h : null,
                material: mat,
                ups: upNum > 0 ? upNum : 1,
                pcs: pcsNum > 0 ? pcsNum : null,
                desc: String(p.desc || p.name || '').trim()
              });
            }
          }
        }

        systemOptions = {
          materials: [...materialSet],
          ups: [...upsSet].sort((a, b) => a - b),
          pcsOptions: [...pcsSet].sort((a, b) => a - b),
          sizes: [...sizeMap.values()].sort((a, b) => (a.width || 0) - (b.width || 0) || (a.height || 0) - (b.height || 0))
        };
      } catch (err) {
        console.warn('Sample system options load warning:', err);
      }
    }

    return respond({
      requests: rows.slice(0, pageSize).map(mapSample),
      page,
      pageSize,
      hasMore: rows.length > pageSize,
      isAdmin: sampleIsAdmin,
      pendingCount,
      statuses: SAMPLE_STATUSES,
      ...(systemOptions ? { systemOptions } : {})
    });
  }

  if (action === 'submit_sample_request') {
    const labelSize = String(body.labelSize || '').trim();
    if (!labelSize) return fail('Label size is required');
    const pcs = Math.floor(Number(body.pcsPerRoll) || 0);
    const rolls = Math.max(Math.floor(Number(body.rolls) || 1), 1);
    const notes = String(body.notes || '').trim().slice(0, 2000);
    const voiceBase64 = String(body.voiceBase64 || '');
    const voiceDur = Math.max(Math.floor(Number(body.voiceDurationSec) || 0), 0);

    const now = new Date().toISOString();
    const requestNo = 'SMP-' + now.slice(0, 10).replace(/-/g, '') + '-' + String(Math.floor(1000 + Math.random() * 9000));

    let voicePath = '';
    if (voiceBase64) {
      try {
        voicePath = await uploadSampleVoice(voiceBase64, String(body.voiceFileName || 'voice.m4a'));
      } catch (e: any) {
        return fail(e?.message || String(e));
      }
    }

    const history = [{ action: 'Sample Requested', by: user.display || user.username, at: now, status: 'Pending' }];
    const inserted = await db('spgs_sample_requests', 'POST', {
      workspace,
      request_no: requestNo,
      requester: user.username,
      requester_display: user.display || user.username,
      customer_name: String(body.customerName || '').trim().slice(0, 200),
      label_size: labelSize.slice(0, 80),
      pcs_per_roll: pcs > 0 ? pcs : null,
      rolls,
      material: String(body.material || '').trim().slice(0, 120),
      layout: String(body.layout || '').trim().slice(0, 80),
      notes,
      voice_bucket: voicePath ? SAMPLE_BUCKET : '',
      voice_path: voicePath,
      voice_duration_sec: voiceDur,
      status: 'Pending',
      history,
      created_at: now,
      updated_at: now
    });
    const createdRow = inserted[0];

    // If user included an opening text or voice message, seed the chat thread too.
    if (createdRow?.id && (notes || voicePath)) {
      try {
        await db('spgs_sample_request_messages', 'POST', {
          request_id: createdRow.id,
          workspace,
          sender: user.username,
          sender_display: user.display || user.username,
          sender_role: sampleIsAdmin ? 'admin' : 'user',
          message_type: voicePath ? 'voice' : 'text',
          body: notes,
          voice_bucket: voicePath ? SAMPLE_BUCKET : '',
          voice_path: voicePath,
          voice_duration_sec: voiceDur,
          created_at: now
        });
      } catch (err) {
        console.warn('Initial chat message seed warning:', err);
      }
    }

    return respond({ ok: true, requestNo, request: createdRow ? mapSample(createdRow) : null });
  }

  if (action === 'sample_messages') {
    const sid = String(body.id || '').trim();
    if (!sid) return fail('Request id required');
    const reqRows = await db('spgs_sample_requests?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(sid) + '&select=' + sampleSelect + '&limit=1');
    if (!reqRows.length) return fail('Sample request not found', 404);
    const r = reqRows[0];
    if (!sampleIsAdmin && String(r.requester).toLowerCase() !== String(user.username).toLowerCase()) {
      return fail('Not allowed', 403);
    }
    let msgRows: any[] = [];
    try {
      msgRows = await db('spgs_sample_request_messages?workspace=eq.' + eq(workspace) + '&request_id=eq.' + eq(sid) + '&order=created_at.asc&limit=200');
    } catch (err) {
      console.warn('Sample messages read warning:', err);
    }
    const messages = (msgRows || []).map(mapSampleMsg);
    // Backwards-compatibility: if an older request has no chat rows yet, show its legacy note/voice/adminNote.
    if (messages.length === 0) {
      if (r.notes || r.voice_path) {
        messages.push({
          id: 'legacy_req_' + r.id,
          requestId: r.id,
          sender: r.requester,
          senderName: r.requester_display || r.requester,
          senderRole: 'user',
          type: r.voice_path ? 'voice' : 'text',
          body: r.notes || '',
          hasVoice: Boolean(r.voice_path),
          voiceDurationSec: r.voice_duration_sec || 0,
          legacyRequestVoice: Boolean(r.voice_path),
          createdAt: r.created_at
        });
      }
      if (r.admin_note) {
        messages.push({
          id: 'legacy_adm_' + r.id,
          requestId: r.id,
          sender: 'admin',
          senderName: 'SoftCreation Admin',
          senderRole: 'admin',
          type: 'text',
          body: r.admin_note,
          hasVoice: false,
          voiceDurationSec: 0,
          createdAt: r.updated_at || r.created_at
        });
      }
    }
    return respond({ ok: true, request: mapSample(r), messages });
  }

  if (action === 'send_sample_message') {
    const sid = String(body.id || '').trim();
    if (!sid) return fail('Request id required');
    const msgBody = String(body.body || '').trim().slice(0, 2000);
    const voiceBase64 = String(body.voiceBase64 || '');
    const voiceDur = Math.max(Math.floor(Number(body.voiceDurationSec) || 0), 0);
    if (!msgBody && !voiceBase64) return fail('Enter a message or record a voice note');

    const reqRows = await db('spgs_sample_requests?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(sid) + '&select=id,requester&limit=1');
    if (!reqRows.length) return fail('Sample request not found', 404);
    if (!sampleIsAdmin && String(reqRows[0].requester).toLowerCase() !== String(user.username).toLowerCase()) {
      return fail('Not allowed', 403);
    }

    let voicePath = '';
    if (voiceBase64) {
      try {
        voicePath = await uploadSampleVoice(voiceBase64, String(body.voiceFileName || 'voice.m4a'));
      } catch (e: any) {
        return fail(e?.message || String(e));
      }
    }

    const now = new Date().toISOString();
    const inserted = await db('spgs_sample_request_messages', 'POST', {
      request_id: sid,
      workspace,
      sender: user.username,
      sender_display: user.display || user.username,
      sender_role: sampleIsAdmin ? 'admin' : 'user',
      message_type: voicePath ? 'voice' : 'text',
      body: msgBody,
      voice_bucket: voicePath ? SAMPLE_BUCKET : '',
      voice_path: voicePath,
      voice_duration_sec: voiceDur,
      created_at: now
    });

    // Bump updated_at so the latest active request moves to top of the list.
    await fetch(`${url}/rest/v1/spgs_sample_requests?workspace=eq.${eq(workspace)}&id=eq.${eq(sid)}`, {
      method: 'PATCH',
      headers: { apikey: secret, Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' },
      body: JSON.stringify({ updated_at: now })
    });

    return respond({ ok: true, message: inserted[0] ? mapSampleMsg(inserted[0]) : null });
  }

  if (action === 'update_sample_request') {
    if (!sampleIsAdmin) return fail('Only admins can update sample requests', 403);
    const sid = String(body.id || '').trim();
    if (!sid) return fail('Request id required');
    const status = String(body.status || '').trim();
    if (!SAMPLE_STATUSES.includes(status)) return fail('Invalid status');
    const found = await db('spgs_sample_requests?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(sid) + '&select=id,status,admin_note,history&limit=1');
    if (!found.length) return fail('Sample request not found', 404);
    const prev = found[0];
    const adminNote = body.adminNote === undefined ? String(prev.admin_note || '') : String(body.adminNote || '').trim().slice(0, 1000);
    const now = new Date().toISOString();
    const history = [...(Array.isArray(prev.history) ? prev.history : []), {
      action: prev.status === status ? 'Note Updated' : `Status: ${prev.status} → ${status}`,
      by: user.display || user.username,
      at: now,
      status,
      note: adminNote
    }];
    const res = await fetch(`${url}/rest/v1/spgs_sample_requests?workspace=eq.${eq(workspace)}&id=eq.${eq(sid)}`, {
      method: 'PATCH',
      headers: { apikey: secret, Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json', Prefer: 'return=representation' },
      body: JSON.stringify({ status, admin_note: adminNote, history, updated_at: now })
    });
    if (!res.ok) return fail('Update failed: ' + (await res.text()).slice(0, 140));
    const out = await res.json();

    // Post a status update pill into the chat thread
    if (prev.status !== status) {
      try {
        await db('spgs_sample_request_messages', 'POST', {
          request_id: sid,
          workspace,
          sender: user.username,
          sender_display: user.display || user.username,
          sender_role: 'admin',
          message_type: 'status',
          body: `Status updated to ${status}`,
          created_at: now
        });
      } catch (err) {
        console.warn('Status chat pill warning:', err);
      }
    }

    const pendingCount = await countPendingSamples();
    return respond({ ok: true, request: out[0] ? mapSample(out[0]) : null, pendingCount });
  }

  if (action === 'sample_voice_url') {
    const msgId = String(body.messageId || '').trim();
    const sid = String(body.id || '').trim();
    let bucket = SAMPLE_BUCKET;
    let voicePath = '';
    let owner = '';

    if (msgId && !msgId.startsWith('legacy_')) {
      const mRows = await db('spgs_sample_request_messages?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(msgId) + '&select=request_id,voice_bucket,voice_path&limit=1');
      if (!mRows.length || !mRows[0].voice_path) return fail('Voice note not found', 404);
      const reqRows = await db('spgs_sample_requests?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(mRows[0].request_id) + '&select=requester&limit=1');
      owner = String(reqRows[0]?.requester || '');
      bucket = mRows[0].voice_bucket || SAMPLE_BUCKET;
      voicePath = String(mRows[0].voice_path);
    } else {
      if (!sid) return fail('Request id required');
      const rows = await db('spgs_sample_requests?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(sid) + '&select=requester,voice_bucket,voice_path&limit=1');
      if (!rows.length || !rows[0].voice_path) return fail('Voice note not found', 404);
      owner = String(rows[0].requester || '');
      bucket = rows[0].voice_bucket || SAMPLE_BUCKET;
      voicePath = String(rows[0].voice_path);
    }

    if (!sampleIsAdmin && owner.toLowerCase() !== String(user.username).toLowerCase()) {
      return fail('Not allowed', 403);
    }
    const encPath = voicePath.split('/').map(encodeURIComponent).join('/');
    const r = await fetch(`${url}/storage/v1/object/sign/${bucket}/${encPath}`, {
      method: 'POST',
      headers: { apikey: secret, Authorization: 'Bearer ' + secret, 'Content-Type': 'application/json' },
      body: JSON.stringify({ expiresIn: 3600 })
    });
    const data = await r.json();
    if (!data.signedURL) return fail('Could not sign voice note URL', 500);
    return respond({ ok: true, url: `${url}/storage/v1${data.signedURL}` });
  }

  if (action === 'delete_sample_request') {
    if (!sampleIsAdmin) return fail('Only admins can delete sample requests', 403);
    const sid = String(body.id || '').trim();
    if (!sid) return fail('Request id required');
    const found = await db('spgs_sample_requests?workspace=eq.' + eq(workspace) + '&id=eq.' + eq(sid) + '&select=id,voice_bucket,voice_path&limit=1');
    if (!found.length) return fail('Sample request not found', 404);
    const row = found[0];
    const pathsToDelete: Array<{ bucket: string; path: string }> = [];
    if (row.voice_path) {
      pathsToDelete.push({ bucket: row.voice_bucket || SAMPLE_BUCKET, path: String(row.voice_path) });
    }
    try {
      const mRows = await db('spgs_sample_request_messages?workspace=eq.' + eq(workspace) + '&request_id=eq.' + eq(sid) + '&select=voice_bucket,voice_path&limit=200');
      for (const m of (mRows || [])) {
        if (m.voice_path) pathsToDelete.push({ bucket: m.voice_bucket || SAMPLE_BUCKET, path: String(m.voice_path) });
      }
    } catch (_) {}
    for (const item of pathsToDelete) {
      try {
        const encPath = item.path.split('/').map(encodeURIComponent).join('/');
        await fetch(`${url}/storage/v1/object/${item.bucket}/${encPath}`, {
          method: 'DELETE',
          headers: { apikey: secret, Authorization: 'Bearer ' + secret }
        });
      } catch (err) {
        console.warn('Voice note delete cleanup warning:', err);
      }
    }
    const del = await fetch(`${url}/rest/v1/spgs_sample_requests?workspace=eq.${eq(workspace)}&id=eq.${eq(sid)}`, {
      method: 'DELETE',
      headers: { apikey: secret, Authorization: 'Bearer ' + secret }
    });
    if (!del.ok) return fail('Delete failed: ' + (await del.text()).slice(0, 140));
    const pendingCount = await countPendingSamples();
    return respond({ ok: true, deleted: true, id: sid, pendingCount });
  }

  return fail('Unknown action', 404);
}

Deno.serve(async req => {
  try {
    return await handler(req);
  } catch (e: any) {
    console.error('SPGS Mobile Handler Error:', e);
    const msg = String(e?.message || e || 'Unknown internal error');
    return fail('Server error: ' + msg.slice(0, 240), 500);
  }
});
