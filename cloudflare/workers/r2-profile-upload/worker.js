import { AwsClient } from 'aws4fetch';
import {
  ACCOUNT_DELETE_CHALLENGE_PATH,
  ACCOUNT_DELETE_PATH,
  AccountDeletionError,
  MAX_SIGNING_DELAY_MS,
  SIGNED_PUT_TTL_SECONDS,
  assertPresignedWithin,
  assertUploadsAllowed,
  handleAccountDeletion,
  handleAccountDeletionChallenge,
  runDeletionFinalizer,
} from './account_deletion.js';
import { stagingRequestAllowed } from './staging_gate.js';
import { ActiveSessionUnavailable, isCurrentAppSession } from './active_session.js';
import { PHONE_VERIFICATION_PATHS, handlePhoneVerificationRequest } from './phone_verification.js';
import {
  TOOLKIT_PUT_SIGNED_HEADERS,
  handleToolkitDocumentRequest,
  runToolkitDocumentSweeps,
} from './toolkit_documents.js';
import { toHex } from './toolkit_content.js';

/**
 * Private profile-image and offer-media lifecycle worker.
 *
 * Public endpoints:
 *   POST /authorize              (profile image)
 *   POST /confirm                (profile image)
 *   GET  /profile-image-url      (profile image)
 *   POST /offer-media/authorize
 *   POST /offer-media/confirm
 *   GET  /offer-media
 *   POST /offer-media/remove
 *   POST /owner-media/authorize
 *   POST /owner-media/confirm
 *   GET  /owner-media
 *   POST /owner-media/remove
 *   POST /quotation-media/authorize
 *   POST /quotation-media/confirm
 *   GET  /quotation-media
 *   POST /quotation-media/remove
 *   POST /offer-plan/authorize
 *   POST /offer-plan/confirm
 *   GET  /offer-plan
 *   POST /offer-plan/remove
 *   POST /owner-plan/authorize
 *   POST /owner-plan/confirm
 *   GET  /owner-plan
 *   POST /owner-plan/remove
 *   POST /toolkit-documents/authorize|confirm|status|rename|remove
 *   GET  /toolkit-documents, GET /toolkit-documents/download
 *                          (Toolkit cloud documents; see toolkit_documents.js.
 *                          Answer 404 unless TOOLKIT_DOCUMENTS_ENABLED is "true")
 *   POST /account/delete   (see account_deletion.js)
 *   POST /account/delete/challenge (recent reauthentication for Delete Account:
 *                          phone code, Google or Apple; see account_deletion.js
 *                          and provider_reauth.js)
 *   POST /account/contact-phone/start|confirm, /account/phone-identity/start|confirm
 *                          (Model X phone numbers; see phone_verification.js.
 *                          Answer 503 until an SMS verification provider is set)
 *
 * Scheduled:
 *   account deletion finalizer (see account_deletion.js)
 *   offer-media cleanup sweeps (runOfferMediaSweeps; OFF unless configured)
 *   owner-media cleanup sweeps (runOwnerMediaSweeps; OFF unless configured)
 *   offer-plan / owner-plan cleanup sweeps (runOfferPlanSweeps /
 *     runOwnerPlanSweeps; same switches as the Offer / Owner media sweeps)
 *   Toolkit document cleanup (runToolkitDocumentSweeps; OFF unless
 *     TOOLKIT_DOCUMENT_SWEEP_MODE is configured)
 *
 * Land / plot plans (Arabic: مخطط الأرض / مخطط القطعة). Each Offer and each Owner
 * record has at most ONE dedicated plan: an image or a document (PDF, DOC,
 * DOCX), kept apart from the photo and video gallery above. The plan is the
 * parent's `plan_media_id` column (see PLAN_PARENTS), never a gallery link, so
 * it can neither consume a gallery place nor appear in a gallery listing. Its
 * object keys have their own segment, `profiles/<uid>/offer-plans/<id>/` or
 * `profiles/<uid>/owner-plans/<id>/`: still inside the account prefix that
 * account deletion sweeps, and outside the gallery's `offers/` / `owners/`
 * patterns, so no gallery query or sweep can touch a plan object. Replacing a
 * plan uploads and verifies the candidate first; the database function then
 * switches the pointer and retires the old object in one transaction, so a
 * failed replacement never costs the existing plan. A DOC or DOCX is verified to
 * be a Word document, not merely an Office container (see proveWordDocument).
 *
 * Owner media (the Owner records' private photos and videos) is the same
 * lifecycle as Offer media, run for a different parent record: the same types,
 * limits, idempotency, removal and sweeps, with its own table (`owners`), link
 * table (`owner_media`), key segment (`profiles/<uid>/owners/<ownerRecordId>/`)
 * and confirm function (`confirm_owner_media_upload`). See MEDIA_PARENTS.
 *
 * Offer media identity: the app generates each item's `mediaObjectId` once,
 * on the device, and it stays the item's identity everywhere — the
 * `media_objects` row, the R2 key and the app's local cache. Authorize,
 * confirm and remove are idempotent on it, so retrying the same logical
 * upload can never create a second object.
 *
 * Offer media deliberately reuses the profile image's own R2 object-key
 * prefix, `profiles/<uid>/...` (nesting under it as
 * `profiles/<uid>/offers/<offerId>/<mediaId>.<ext>`), rather than a separate
 * top-level prefix. `account_deletion.js`'s `removeAccountMedia` inventories
 * every `media_objects` row for the account and requires every object key to
 * start with that same per-account prefix — see its own comment: "a key
 * outside the account's prefix... deletion stops rather than orphan it." A
 * separate `offers/...` prefix would make that check throw
 * `media_cleanup_failed` for any account that ever attached offer media,
 * breaking account deletion. Nesting under the existing prefix keeps offer
 * media inside the account-deletion sweep with no change to that file.
 */

const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
const MAX_OFFER_VIDEO_BYTES = 100 * 1024 * 1024;
// Owner decision: at most 10 media items (images and videos together) per
// Offer. Enforced atomically at confirm time by the database function
// `confirm_offer_media_upload`, which locks the Offer row, counts its ready
// media in this bucket, attaches the upload at the next position and marks it
// ready in one transaction, so two concurrent confirms can never both take
// the last place.
const MAX_MEDIA_PER_OFFER = 10;
// Owner decision: three minutes per video, enforced here on the trusted
// server, not only in the app. The tolerance absorbs encoder rounding (a clip
// the camera reports as 3:00 can measure a few tens of milliseconds over).
const MAX_VIDEO_DURATION_MS = 3 * 60 * 1000;
const VIDEO_DURATION_TOLERANCE_MS = 1000;
// Bounds on reading an ISO base-media file's box structure: a video's `moov`
// box may sit at the end of the file (phone cameras usually write it last), so
// it is reached by walking top-level box headers, each a tiny ranged read,
// rather than by downloading the file.
const MAX_BOX_WALK_STEPS = 24;
const BOX_HEADER_BYTES = 16;
const MOOV_SCAN_BYTES = 512;
// Offer media only. Profile images keep their own image-only allowlist
// (isAllowedContentType below), which this table deliberately does not touch.
// `acceptsUploads: false` keeps a type readable for media that already exists
// while refusing new uploads of it: the app converts HEIC/HEIF photos to JPEG
// on the device, so new Offer media never depends on platform HEIF decoding.
const OFFER_MEDIA_TYPES = {
  'image/jpeg': { extension: 'jpg', mediaType: 'image', maxBytes: MAX_IMAGE_BYTES, acceptsUploads: true },
  'image/png': { extension: 'png', mediaType: 'image', maxBytes: MAX_IMAGE_BYTES, acceptsUploads: true },
  'image/webp': { extension: 'webp', mediaType: 'image', maxBytes: MAX_IMAGE_BYTES, acceptsUploads: true },
  'image/heic': { extension: 'heic', mediaType: 'image', maxBytes: MAX_IMAGE_BYTES, acceptsUploads: false },
  'video/mp4': { extension: 'mp4', mediaType: 'video', maxBytes: MAX_OFFER_VIDEO_BYTES, acceptsUploads: true },
  'video/quicktime': { extension: 'mov', mediaType: 'video', maxBytes: MAX_OFFER_VIDEO_BYTES, acceptsUploads: true },
  'video/3gpp': { extension: '3gp', mediaType: 'video', maxBytes: MAX_OFFER_VIDEO_BYTES, acceptsUploads: true },
};
const OFFER_MEDIA_CONFIRM_RPC = '/rest/v1/rpc/confirm_offer_media_upload';
// Scheduled Offer-media cleanup. Ships `off` (a missing or unknown value is
// also off); `dry_run` performs the same selections and only counts them;
// `on` deletes. Owner decision: media of a soft-deleted Offer and failed
// uploads are kept this long before the sweep removes them.
const OFFER_MEDIA_SWEEP_MODES = new Set(['off', 'dry_run', 'on']);
const OFFER_MEDIA_SWEEP_BATCH = 10;
const OFFER_MEDIA_SWEEP_DRY_RUN_LIMIT = 100;
const OFFER_MEDIA_RETENTION_MS = 7 * 24 * 60 * 60 * 1000;
// Every sweep is confined to Offer media keys; profile images are never
// touched by it.
const OFFER_MEDIA_KEY_PATTERN = 'profiles/*/offers/*';
// Owner decision (2026-09-28): Owner media follows the Offer media rules —
// the same types and size limits (OFFER_MEDIA_TYPES), three minutes per video,
// at most 10 items per Owner record, and 7 days' retention for the media of a
// soft-deleted Owner. The limit is enforced atomically at confirm time by
// `confirm_owner_media_upload`, exactly as for Offers.
const MAX_MEDIA_PER_OWNER = 10;
const OWNER_MEDIA_CONFIRM_RPC = '/rest/v1/rpc/confirm_owner_media_upload';
const OWNER_MEDIA_KEY_PATTERN = 'profiles/*/owners/*';
const QUOTATION_MEDIA_KEY_PATTERN = 'profiles/*/quotations/*';
const QUOTATION_MEDIA_TYPES = Object.freeze({
  office_logo: Object.freeze({
    'image/jpeg': { extension: 'jpg', mediaType: 'image', maxBytes: MAX_IMAGE_BYTES },
    'image/png': { extension: 'png', mediaType: 'image', maxBytes: MAX_IMAGE_BYTES },
    'image/webp': { extension: 'webp', mediaType: 'image', maxBytes: MAX_IMAGE_BYTES },
  }),
  quotation_pdf: Object.freeze({
    'application/pdf': { extension: 'pdf', mediaType: 'pdf', maxBytes: 20 * 1024 * 1024 },
  }),
});
const QUOTATION_ROLE_COLUMNS = Object.freeze({
  office_logo: Object.freeze({ column: 'office_logo_media_id', linkRole: 'logo' }),
  quotation_pdf: Object.freeze({ column: 'pdf_media_id', linkRole: 'pdf' }),
});
// Owner decision (2026-10-12): one dedicated land / plot plan per Offer and per
// Owner record, an image (the accepted gallery image types and size) or a
// document of at most 25 MiB. `mediaType` is the `media_objects.media_type`
// enum value: DOC and DOCX have no enum member of their own, so they are
// `unknown` and are told apart by their content type. The database's
// `plan_attachment_rules` function holds the same table.
const MAX_PLAN_DOCUMENT_BYTES = 25 * 1024 * 1024;
const DOCX_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
const PLAN_MEDIA_TYPES = Object.freeze({
  'image/jpeg': Object.freeze({ extension: 'jpg', mediaType: 'image', kind: 'image', maxBytes: MAX_IMAGE_BYTES }),
  'image/png': Object.freeze({ extension: 'png', mediaType: 'image', kind: 'image', maxBytes: MAX_IMAGE_BYTES }),
  'image/webp': Object.freeze({ extension: 'webp', mediaType: 'image', kind: 'image', maxBytes: MAX_IMAGE_BYTES }),
  'application/pdf': Object.freeze({ extension: 'pdf', mediaType: 'pdf', kind: 'document', maxBytes: MAX_PLAN_DOCUMENT_BYTES }),
  'application/msword': Object.freeze({ extension: 'doc', mediaType: 'unknown', kind: 'document', maxBytes: MAX_PLAN_DOCUMENT_BYTES }),
  [DOCX_CONTENT_TYPE]: Object.freeze({ extension: 'docx', mediaType: 'unknown', kind: 'document', maxBytes: MAX_PLAN_DOCUMENT_BYTES }),
});
// At most this many plan uploads may be waiting (authorized, not yet confirmed
// and younger than the abandoned-upload cutoff) for one record, which bounds
// what a client can reserve in private storage. A retry of the same upload
// reuses its id and is never counted twice.
const MAX_PENDING_PLAN_UPLOADS = 3;

/**
 * The records private media can belong to. Everything that differs between an
 * Offer's media and an Owner's is here; the lifecycle itself — types, sizes,
 * duration, idempotent authorize/confirm/remove and the sweeps — is shared.
 *
 * Each parent keeps its own route prefix, its own confirm function and its own
 * key segment, so neither can attach, list or remove the other's media: every
 * check below compares a row's object key with the parent's own key.
 */
const MEDIA_PARENTS = Object.freeze({
  offer: Object.freeze({
    title: 'Offer',
    noun: 'offer',
    idField: 'offerId',
    table: 'offers',
    linkTable: 'offer_media',
    linkColumn: 'offer_id',
    keySegment: 'offers',
    keyPattern: OFFER_MEDIA_KEY_PATTERN,
    confirmRpc: OFFER_MEDIA_CONFIRM_RPC,
    rpcParentParam: 'p_offer_id',
    maxItems: MAX_MEDIA_PER_OFFER,
    notFoundCode: 'offer_not_found',
    limitCode: 'offer_media_limit_reached',
    sweepModeVar: 'OFFER_MEDIA_SWEEP_MODE',
    sweepLogTag: 'offer-media-sweep',
    deletedParentReportKey: 'deletedOfferMedia',
  }),
  owner: Object.freeze({
    title: 'Owner',
    noun: 'owner',
    idField: 'ownerRecordId',
    table: 'owners',
    linkTable: 'owner_media',
    linkColumn: 'owner_record_id',
    keySegment: 'owners',
    keyPattern: OWNER_MEDIA_KEY_PATTERN,
    confirmRpc: OWNER_MEDIA_CONFIRM_RPC,
    rpcParentParam: 'p_owner_record_id',
    maxItems: MAX_MEDIA_PER_OWNER,
    notFoundCode: 'owner_not_found',
    limitCode: 'owner_media_limit_reached',
    sweepModeVar: 'OWNER_MEDIA_SWEEP_MODE',
    sweepLogTag: 'owner-media-sweep',
    deletedParentReportKey: 'deletedOwnerMedia',
  }),
  quotation: Object.freeze({
    title: 'Quotation', noun: 'quotation', idField: 'quotationId',
    table: 'quotations', linkTable: 'quotation_media', linkColumn: 'quotation_id',
    keySegment: 'quotations', keyPattern: QUOTATION_MEDIA_KEY_PATTERN,
    sweepModeVar: 'QUOTATION_MEDIA_SWEEP_MODE',
    sweepLogTag: 'quotation-media-sweep',
    deletedParentReportKey: 'deletedQuotationMedia',
  }),
});
// The records a land / plot plan can belong to. A plan is not an item of the
// record's gallery (it has no `offer_media` / `owner_media` row): it is the
// record's `plan_media_id` pointer, with routes, key segment and confirm / remove
// functions of its own, so neither record kind can reach the other's plan.
const PLAN_PARENTS = Object.freeze({
  offer: Object.freeze({
    title: 'Offer',
    noun: 'offer',
    idField: 'offerId',
    table: 'offers',
    keySegment: 'offer-plans',
    keyPattern: 'profiles/*/offer-plans/*',
    confirmRpc: '/rest/v1/rpc/confirm_offer_plan_upload',
    removeRpc: '/rest/v1/rpc/remove_offer_plan',
    rpcParentParam: 'p_offer_id',
    notFoundCode: 'offer_not_found',
    // Plans follow their parent's own cleanup switch: no new configuration.
    sweepModeVar: 'OFFER_MEDIA_SWEEP_MODE',
    sweepLogTag: 'offer-plan-sweep',
    deletedParentReportKey: 'deletedOfferPlans',
  }),
  owner: Object.freeze({
    title: 'Owner',
    noun: 'owner',
    idField: 'ownerRecordId',
    table: 'owners',
    keySegment: 'owner-plans',
    keyPattern: 'profiles/*/owner-plans/*',
    confirmRpc: '/rest/v1/rpc/confirm_owner_plan_upload',
    removeRpc: '/rest/v1/rpc/remove_owner_plan',
    rpcParentParam: 'p_owner_record_id',
    notFoundCode: 'owner_not_found',
    sweepModeVar: 'OWNER_MEDIA_SWEEP_MODE',
    sweepLogTag: 'owner-plan-sweep',
    deletedParentReportKey: 'deletedOwnerPlans',
  }),
});
// ISO base-media `ftyp` brands, matched case-sensitively as written in the
// file. HEIF image brands are handled by detectImageMimeFromBytes.
const MP4_BRANDS = new Set(['isom', 'iso2', 'iso3', 'iso4', 'iso5', 'iso6', 'mp41', 'mp42', 'avc1', 'M4V ', 'M4VH', 'M4VP', 'dash', 'mmp4', 'MSNV', 'f4v ']);
const QUICKTIME_BRANDS = new Set(['qt  ']);
const THREE_GPP_BRANDS = new Set(['3gp4', '3gp5', '3gp6', '3gp7', '3ge6', '3ge7', '3gg6']);
// Shared with account deletion, whose finalization window is derived from it.
const PUT_URL_TTL_SECONDS = SIGNED_PUT_TTL_SECONDS;
const GET_URL_TTL_SECONDS = 900;
const PENDING_CLEANUP_AGE_MS = 24 * 60 * 60 * 1000;
const SIGNATURE_BYTES_TO_READ = 64;
const MEDIA_ID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export default {
  async fetch(request, env, ctx) {
    if (request.method === 'OPTIONS') return corsResponse(null, 204, env);

    // Staging only (no-op when STAGING_TEST_KEY is not bound, as in production).
    // Runs before any Supabase, R2 or account logic.
    if (!(await stagingRequestAllowed(request, env))) {
      return corsResponse({ error: 'Forbidden' }, 403, env);
    }

    const path = new URL(request.url).pathname;
    if (request.method === 'POST' && path === ACCOUNT_DELETE_PATH) {
      // Handed to waitUntil as well, so a client that disconnects mid-request
      // does not cancel a deletion between its R2 cleanup and its auth delete.
      // The handler never rejects and returns only fixed error codes.
      const deletion = handleAccountDeletion(request, env, { respond: corsResponse });
      ctx?.waitUntil?.(deletion);
      return deletion;
    }
    if (request.method === 'POST' && path === ACCOUNT_DELETE_CHALLENGE_PATH) {
      // Phone accounts: sends the deletion code. Never rejects.
      return handleAccountDeletionChallenge(request, env, { respond: corsResponse });
    }
    if (request.method === 'POST' && PHONE_VERIFICATION_PATHS.includes(path)) {
      // Never rejects; returns only fixed error codes.
      return handlePhoneVerificationRequest(request, env, { respond: corsResponse });
    }
    try {
      if (request.method === 'POST' && path === '/authorize') return await handleAuthorize(request, env);
      if (request.method === 'POST' && path === '/confirm') return await handleConfirm(request, env);
      if (request.method === 'GET' && path === '/profile-image-url') return await handleProfileImageUrl(request, env);
      if (request.method === 'POST' && path === '/offer-media/authorize') return await handleMediaAuthorize(request, env, MEDIA_PARENTS.offer);
      if (request.method === 'POST' && path === '/offer-media/confirm') return await handleMediaConfirm(request, env, MEDIA_PARENTS.offer);
      if (request.method === 'GET' && path === '/offer-media') return await handleMediaList(request, env, MEDIA_PARENTS.offer);
      if (request.method === 'POST' && path === '/offer-media/remove') return await handleMediaRemove(request, env, MEDIA_PARENTS.offer);
      if (request.method === 'POST' && path === '/owner-media/authorize') return await handleMediaAuthorize(request, env, MEDIA_PARENTS.owner);
      if (request.method === 'POST' && path === '/owner-media/confirm') return await handleMediaConfirm(request, env, MEDIA_PARENTS.owner);
      if (request.method === 'GET' && path === '/owner-media') return await handleMediaList(request, env, MEDIA_PARENTS.owner);
      if (request.method === 'POST' && path === '/owner-media/remove') return await handleMediaRemove(request, env, MEDIA_PARENTS.owner);
      if (request.method === 'POST' && path === '/quotation-media/authorize') return await handleQuotationAuthorize(request, env);
      if (request.method === 'POST' && path === '/quotation-media/confirm') return await handleQuotationConfirm(request, env);
      if (request.method === 'GET' && path === '/quotation-media') return await handleQuotationList(request, env);
      if (request.method === 'POST' && path === '/quotation-media/remove') return await handleQuotationRemove(request, env);
      if (request.method === 'POST' && path === '/offer-plan/authorize') return await handlePlanAuthorize(request, env, PLAN_PARENTS.offer);
      if (request.method === 'POST' && path === '/offer-plan/confirm') return await handlePlanConfirm(request, env, PLAN_PARENTS.offer);
      if (request.method === 'GET' && path === '/offer-plan') return await handlePlanGet(request, env, PLAN_PARENTS.offer);
      if (request.method === 'POST' && path === '/offer-plan/remove') return await handlePlanRemove(request, env, PLAN_PARENTS.offer);
      if (request.method === 'POST' && path === '/owner-plan/authorize') return await handlePlanAuthorize(request, env, PLAN_PARENTS.owner);
      if (request.method === 'POST' && path === '/owner-plan/confirm') return await handlePlanConfirm(request, env, PLAN_PARENTS.owner);
      if (request.method === 'GET' && path === '/owner-plan') return await handlePlanGet(request, env, PLAN_PARENTS.owner);
      if (request.method === 'POST' && path === '/owner-plan/remove') return await handlePlanRemove(request, env, PLAN_PARENTS.owner);
      if (path === '/toolkit-documents' || path.startsWith('/toolkit-documents/')) {
        const toolkit = await handleToolkitDocumentRequest(request, env, toolkitDocumentDeps());
        if (toolkit) return toolkit;
      }
      return corsResponse({ error: 'Not found' }, 404, env);
    } catch (error) {
      console.error('[r2-profile-upload] request failed', error);
      return corsResponse(
        error instanceof WorkerError
          ? { error: error.message, ...(error.code ? { code: error.code } : {}) }
          : { error: 'Internal error' },
        error instanceof WorkerError ? error.status : 500,
        env,
      );
    }
  },

  // Server-owned completion of account deletions. Needs no client and accepts
  // no client identity; see runDeletionFinalizer.
  async scheduled(_controller, env, ctx) {
    ctx.waitUntil(runDeletionFinalizer(env));
    // Independent of the finalizer and never reject. Each does nothing unless
    // its own OFFER_MEDIA_SWEEP_MODE / OWNER_MEDIA_SWEEP_MODE is explicitly
    // configured.
    ctx.waitUntil(runOfferMediaSweeps(env));
    ctx.waitUntil(runOwnerMediaSweeps(env));
    // Missing mode is off. Enabling this sweep is a separate owner decision.
    ctx.waitUntil(runQuotationMediaSweeps(env));
    // Plans are cleaned under their parent's own switch (OFFER_MEDIA_SWEEP_MODE
    // / OWNER_MEDIA_SWEEP_MODE), so they are off wherever those are off.
    ctx.waitUntil(runOfferPlanSweeps(env));
    ctx.waitUntil(runOwnerPlanSweeps(env));
    // Toolkit documents: its own switch (TOOLKIT_DOCUMENT_SWEEP_MODE), off by
    // default; never rejects.
    ctx.waitUntil(runToolkitDocumentCleanup(env));
  },
};

/** Scheduled Toolkit document cleanup (report only; see runToolkitDocumentSweeps). */
export function runToolkitDocumentCleanup(env, options = {}) {
  return runToolkitDocumentSweeps(env, toolkitDocumentDeps(), options);
}

/**
 * What toolkit_documents.js needs from this file, built on use because
 * WorkerError is declared at the end of the module.
 */
function toolkitDocumentDeps() {
  return {
    respond: corsResponse,
    WorkerError,
    verifyUser: verifySupabaseTokenAndGetUserId,
    supabase: supabaseServiceFetch,
    signPut: signToolkitDocumentPut,
    sha256OfObject: sha256HexOfStoredObject,
    signGet: ({ env, objectKey }) => createPresignedR2Url({
      env, method: 'GET', objectKey, expiresInSeconds: GET_URL_TTL_SECONDS,
    }),
    requireUuid,
    requireConfiguredBucket,
    putTtlSeconds: PUT_URL_TTL_SECONDS,
    getTtlSeconds: GET_URL_TTL_SECONDS,
  };
}

/**
 * The SHA-256 of a stored object, computed by the Worker (null when the object is
 * gone). Used only when TOOLKIT_DOC_VERIFY_SHA256 is "true". The Workers runtime
 * hashes a stream natively (crypto.DigestStream), so the object is never held in
 * memory; outside that runtime (Node tests) a bounded fallback buffers it.
 */
async function sha256HexOfStoredObject(env, objectKey, size) {
  const object = await env.MEDIA_BUCKET.get(objectKey);
  if (!object) return null;
  if (typeof crypto.DigestStream === 'function' && object.body) {
    const digest = new crypto.DigestStream('SHA-256');
    await object.body.pipeTo(digest);
    return toHex(new Uint8Array(await digest.digest));
  }
  if (size > 16 * 1024 * 1024) {
    throw new WorkerError('Digest verification is unavailable for this object', 500);
  }
  return toHex(new Uint8Array(await crypto.subtle.digest('SHA-256', await object.arrayBuffer())));
}

/** A signed PUT for a Toolkit document, refused while the account is being deleted. */
async function signToolkitDocumentPut({ env, userId, objectKey, contentType }) {
  try {
    const quarantineCheckedAt = Date.now();
    await assertUploadsAllowed(userId, env);
    const presignedUrl = await createPresignedR2Url({
      env, method: 'PUT', objectKey, contentType, expiresInSeconds: PUT_URL_TTL_SECONDS,
      // Write once: a replay of this URL after the object exists is refused by R2.
      signedHeaders: TOOLKIT_PUT_SIGNED_HEADERS,
    });
    assertPresignedWithin(presignedUrl, quarantineCheckedAt + MAX_SIGNING_DELAY_MS);
    return presignedUrl;
  } catch (error) {
    if (error instanceof AccountDeletionError) {
      const inProgress = error.code === 'deletion_in_progress';
      throw new WorkerError(
        inProgress ? 'Account deletion in progress' : 'Upload authorization unavailable',
        error.status,
        inProgress ? 'deletion_in_progress' : undefined,
      );
    }
    throw error;
  }
}

async function handleAuthorize(request, env) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  await bestEffortCleanupAbandonedPending(userId, env, profileCleanupScope(userId));

  const body = await readJson(request);
  const { userId: bodyUserId, contentType, contentLength, originalFileName } = body;
  if (bodyUserId !== undefined && bodyUserId !== userId) {
    throw new WorkerError('userId in body does not match authenticated user', 403);
  }
  if (!isAllowedContentType(contentType)) {
    throw new WorkerError('Unsupported content type', 400);
  }
  if (!Number.isInteger(contentLength) || contentLength < 1 || contentLength > MAX_IMAGE_BYTES) {
    throw new WorkerError('contentLength must be an integer between 1 and 10485760 bytes', 400);
  }

  const mediaObjectId = crypto.randomUUID();
  const objectKey = expectedObjectKey(userId, mediaObjectId, contentType);
  const insertRes = await supabaseServiceFetch(env, 'POST', '/rest/v1/media_objects', {
    id: mediaObjectId,
    owner_id: userId,
    bucket: env.R2_BUCKET_NAME,
    object_key: objectKey,
    media_type: 'image',
    content_type: contentType,
    size_bytes: contentLength,
    original_file_name: sanitizeOriginalFileName(originalFileName),
    status: 'pending_upload',
  });
  if (!insertRes.ok) {
    throw new WorkerError('Failed to create pending media metadata', 502);
  }

  try {
    // Account deletion quarantine. The clock is read BEFORE the check and the
    // signature date is bounded by it, so every URL issued here expires before
    // any deletion job that this check could have missed is finalized.
    const quarantineCheckedAt = Date.now();
    await assertUploadsAllowed(userId, env);
    const presignedUrl = await createPresignedR2Url({
      env,
      method: 'PUT',
      objectKey,
      contentType,
      expiresInSeconds: PUT_URL_TTL_SECONDS,
    });
    assertPresignedWithin(presignedUrl, quarantineCheckedAt + MAX_SIGNING_DELAY_MS);
    return corsResponse(
      { presignedUrl, mediaObjectId, objectKey, expiresInSeconds: PUT_URL_TTL_SECONDS },
      200,
      env,
      { 'Cache-Control': 'no-store' },
    );
  } catch (error) {
    await bestEffortDeletePendingMedia(mediaObjectId, userId, env);
    if (error instanceof AccountDeletionError) {
      throw new WorkerError(
        error.code === 'deletion_in_progress' ? 'Account deletion in progress' : 'Upload authorization unavailable',
        error.status,
      );
    }
    throw error;
  }
}

async function handleConfirm(request, env) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const { mediaObjectId } = await readJson(request);
  if (typeof mediaObjectId !== 'string' || !MEDIA_ID_PATTERN.test(mediaObjectId)) {
    throw new WorkerError('mediaObjectId is required', 400);
  }

  const row = await loadOwnedMedia(mediaObjectId, userId, env);
  if (row.bucket !== env.R2_BUCKET_NAME || !isExpectedObjectKey(row, userId)) {
    throw new WorkerError('Media object is not in the configured profile-image bucket', 409);
  }
  if (row.status === 'ready') {
    const linkedId = await loadProfileMediaId(userId, env);
    if (linkedId === mediaObjectId) {
      return corsResponse({ profileMediaId: mediaObjectId, alreadyConfirmed: true }, 200, env);
    }
  }
  if (row.status !== 'pending_upload' && row.status !== 'ready') {
    throw new WorkerError(`Unexpected media status: ${row.status}`, 409);
  }

  const r2Object = await env.MEDIA_BUCKET.head(row.object_key);
  if (!r2Object) {
    await rejectInvalidUpload(row, userId, env, 'Object not found in R2');
  }
  if (r2Object.size < 1 || r2Object.size > MAX_IMAGE_BYTES) {
    await rejectInvalidUpload(row, userId, env, 'R2 object size is invalid');
  }

  const signatureObject = await env.MEDIA_BUCKET.get(row.object_key, {
    range: { offset: 0, length: SIGNATURE_BYTES_TO_READ },
  });
  if (!signatureObject) {
    await rejectInvalidUpload(row, userId, env, 'R2 object body not found');
  }
  const signatureBytes = new Uint8Array(await signatureObject.arrayBuffer());
  const detectedContentType = detectImageMimeFromBytes(signatureBytes);
  const observedContentType = r2Object.httpMetadata?.contentType ?? null;
  if (
    !detectedContentType ||
    detectedContentType !== row.content_type ||
    (observedContentType !== null && observedContentType !== row.content_type)
  ) {
    await rejectInvalidUpload(row, userId, env, 'Uploaded image type does not match authorized metadata');
  }

  const confirmRes = await supabaseServiceFetch(
    env,
    'POST',
    '/rest/v1/rpc/confirm_profile_media_upload',
    {
      p_user_id: userId,
      p_media_id: mediaObjectId,
      p_observed_size: r2Object.size,
      p_observed_content_type: observedContentType || detectedContentType,
    },
    { preferRepresentation: true },
  );
  if (!confirmRes.ok) throw new WorkerError('Profile confirm RPC failed', 502);

  const confirmRows = await confirmRes.json();
  const result = Array.isArray(confirmRows) ? confirmRows[0] : confirmRows;
  const previousMediaId = result?.previous_media_id ?? null;
  if (previousMediaId && previousMediaId !== mediaObjectId) {
    await bestEffortDeleteMediaById(previousMediaId, userId, env);
  }
  return corsResponse(
    {
      profileMediaId: mediaObjectId,
      previousMediaId,
      replacementCleanupAttempted: Boolean(previousMediaId && previousMediaId !== mediaObjectId),
    },
    200,
    env,
  );
}

async function handleProfileImageUrl(request, env) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const mediaObjectId = await loadProfileMediaId(userId, env);
  if (!mediaObjectId) {
    return corsResponse({ profileMediaId: null, profileImageUrl: null }, 200, env, { 'Cache-Control': 'no-store' });
  }

  const mediaRes = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&owner_id=eq.${encodeURIComponent(userId)}&status=eq.ready&select=id,bucket,object_key,content_type`,
  );
  if (!mediaRes.ok) throw new WorkerError('Failed to read profile media metadata', 502);
  const media = (await mediaRes.json())?.[0];
  if (!media) {
    return corsResponse({ profileMediaId: mediaObjectId, profileImageUrl: null }, 200, env, { 'Cache-Control': 'no-store' });
  }
  if (media.bucket !== env.R2_BUCKET_NAME || !isExpectedObjectKey(media, userId)) {
    throw new WorkerError('Profile media is not in the configured profile-image bucket', 409);
  }

  const profileImageUrl = await createPresignedR2Url({
    env,
    method: 'GET',
    objectKey: media.object_key,
    expiresInSeconds: GET_URL_TTL_SECONDS,
  });
  return corsResponse(
    { profileMediaId: mediaObjectId, profileImageUrl, expiresInSeconds: GET_URL_TTL_SECONDS },
    200,
    env,
    { 'Cache-Control': 'no-store' },
  );
}

/**
 * Starts (or resumes) one upload of [parent] media: `POST /offer-media/authorize`
 * with `offerId`, or `POST /owner-media/authorize` with `ownerRecordId`.
 */
async function handleMediaAuthorize(request, env, parent) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);

  const body = await readJson(request);
  const parentId = requireUuid(body[parent.idField], parent.idField);
  // The app sends the id it generated for this item, which makes authorize
  // idempotent: a retry of the same logical upload resumes the same row and
  // R2 key instead of creating a second object. Older builds send none and
  // get a server-generated id, as before.
  const requestedId = body.mediaObjectId == null ? null : requireUuid(body.mediaObjectId, 'mediaObjectId');
  const { contentType, contentLength, originalFileName } = body;
  if (!acceptsOfferUpload(contentType)) {
    throw new WorkerError('Unsupported content type', 400, 'unsupported_media_type');
  }
  const offerType = OFFER_MEDIA_TYPES[contentType];
  if (!Number.isInteger(contentLength) || contentLength < 1 || contentLength > offerType.maxBytes) {
    throw new WorkerError(
      `contentLength must be an integer between 1 and ${offerType.maxBytes} bytes`,
      400,
      offerType.mediaType === 'video' ? 'video_too_large' : 'image_too_large',
    );
  }

  await assertOwnsParent(parent, parentId, userId, env);
  await assertSubscriptionAllowsMediaChange(env, userId, subscriptionSectionOf(parent), parentId, requestedId);
  await bestEffortCleanupAbandonedPending(userId, env, parentCleanupScope(parent, userId, parentId));

  const mediaObjectId = requestedId ?? crypto.randomUUID();
  const upload = {
    parent,
    userId,
    parentId,
    mediaObjectId,
    contentType,
    contentLength,
    offerType,
    objectKey: parentObjectKey(parent, userId, parentId, mediaObjectId, contentType),
  };

  if (requestedId) {
    const existing = await findMediaById(requestedId, env);
    if (existing) return resumeMediaUpload(existing, upload, env);
  }

  // Early, friendly refusal so a full Offer or Owner never transfers a 100 MB
  // upload for nothing. Not the guarantee: that is the database function at
  // confirm.
  await assertParentMediaCapacity(parent, parentId, userId, env, mediaObjectId);

  const insertRes = await supabaseServiceFetch(env, 'POST', '/rest/v1/media_objects', {
    id: mediaObjectId,
    owner_id: userId,
    bucket: env.R2_BUCKET_NAME,
    object_key: upload.objectKey,
    media_type: offerType.mediaType,
    content_type: contentType,
    size_bytes: contentLength,
    original_file_name: sanitizeOriginalFileName(originalFileName),
    status: 'pending_upload',
  });
  if (!insertRes.ok) {
    if (requestedId && insertRes.status === 409) {
      // A concurrent request for the same id created the row first.
      const raced = await findMediaById(requestedId, env);
      if (raced) return resumeMediaUpload(raced, upload, env);
    }
    throw new WorkerError('Failed to create pending media metadata', 502);
  }
  return signMediaUpload(upload, env, { createdNow: true });
}

/**
 * Answers an authorize for an id that already has a `media_objects` row.
 *
 * The id stays bound to the account, parent record (Offer or Owner), key and
 * type it was first authorized for; anything else is refused without touching
 * the row — an id first used for an Offer can never be resumed as an Owner's,
 * because the object key names the parent. A pending row is re-signed for the
 * same key (a partial earlier upload is simply overwritten), a ready one needs
 * no upload at all, and a rejected or removed one is final for this id.
 */
async function resumeMediaUpload(row, upload, env) {
  if (row.owner_id !== upload.userId) {
    // Another account's row: refused, and nothing about it is revealed.
    throw new WorkerError('Media id is not available', 409, 'media_id_conflict');
  }
  if (
    row.bucket !== env.R2_BUCKET_NAME ||
    row.object_key !== upload.objectKey ||
    row.content_type !== upload.contentType
  ) {
    throw new WorkerError('Media id was used for a different upload', 409, 'idempotency_mismatch');
  }
  switch (row.status) {
    case 'pending_upload':
      if (Number(row.size_bytes) !== upload.contentLength) {
        throw new WorkerError('Media id was used for a different upload', 409, 'idempotency_mismatch');
      }
      return signMediaUpload(upload, env, { createdNow: false });
    case 'ready':
      if (!(await findParentMediaLink(upload.parent, upload.parentId, row.id, env))) {
        throw new WorkerError(`Media is not attached to this ${upload.parent.noun}`, 409, 'invalid_state');
      }
      return corsResponse(
        {
          status: 'ready',
          mediaObjectId: row.id,
          objectKey: row.object_key,
          mediaType: upload.offerType.mediaType,
        },
        200,
        env,
        { 'Cache-Control': 'no-store' },
      );
    case 'failed':
      throw new WorkerError('This upload was rejected', 409, 'upload_rejected');
    case 'pending_delete':
    case 'deleted':
      throw new WorkerError('This media was removed', 410, 'media_removed');
    default:
      throw new WorkerError(`Unexpected media status: ${row.status}`, 409, 'invalid_state');
  }
}

/**
 * Issues the signed PUT for [upload], subject to the account-deletion
 * quarantine. [includeObjectKey] is true for the gallery and Quotation routes,
 * which have always answered with it; the plan routes never do.
 */
async function signMediaUpload(upload, env, { createdNow, includeObjectKey = true }) {
  try {
    const quarantineCheckedAt = Date.now();
    await assertUploadsAllowed(upload.userId, env);
    const presignedUrl = await createPresignedR2Url({
      env,
      method: 'PUT',
      objectKey: upload.objectKey,
      contentType: upload.contentType,
      expiresInSeconds: PUT_URL_TTL_SECONDS,
    });
    assertPresignedWithin(presignedUrl, quarantineCheckedAt + MAX_SIGNING_DELAY_MS);
    return corsResponse(
      {
        status: 'pending',
        presignedUrl,
        mediaObjectId: upload.mediaObjectId,
        ...(includeObjectKey ? { objectKey: upload.objectKey } : {}),
        mediaType: upload.offerType.mediaType,
        expiresInSeconds: PUT_URL_TTL_SECONDS,
      },
      200,
      env,
      { 'Cache-Control': 'no-store' },
    );
  } catch (error) {
    // Only a row this request created is withdrawn. A resumed row may already
    // hold uploaded bytes and stays for the next attempt.
    if (createdNow) await bestEffortDeletePendingMedia(upload.mediaObjectId, upload.userId, env);
    if (error instanceof AccountDeletionError) {
      const inProgress = error.code === 'deletion_in_progress';
      throw new WorkerError(
        inProgress ? 'Account deletion in progress' : 'Upload authorization unavailable',
        error.status,
        inProgress ? 'deletion_in_progress' : undefined,
      );
    }
    throw error;
  }
}

/**
 * Verifies an uploaded file and attaches it to its parent record:
 * `POST /offer-media/confirm` or `POST /owner-media/confirm`.
 */
async function handleMediaConfirm(request, env, parent) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const parentId = requireUuid(body[parent.idField], parent.idField);
  const mediaObjectId = requireUuid(body.mediaObjectId, 'mediaObjectId');
  // A client's role/ordinal are neither trusted nor needed: the database
  // function chooses the position. Older builds still send them; ignored.

  await assertOwnsParent(parent, parentId, userId, env);

  const row = await findOwnedMedia(mediaObjectId, userId, env);
  if (!row) throw new WorkerError('Media object not found or not owned by user', 404, 'media_not_found');
  if (row.bucket !== env.R2_BUCKET_NAME || !isExpectedParentObjectKey(parent, row, userId, parentId)) {
    throw new WorkerError(`Media object is not in the configured ${parent.noun}-media location`, 409, 'media_mismatch');
  }
  if (row.status === 'ready') {
    // Ready is only ever set together with the attachment, in one database
    // transaction, so a retry after a lost response finds the work done.
    const link = await findParentMediaLink(parent, parentId, mediaObjectId, env);
    if (!link) throw new WorkerError(`Media is not attached to this ${parent.noun}`, 409, 'invalid_state');
    return corsResponse(
      { [parent.idField]: parentId, mediaObjectId, ordinal: link.ordinal, alreadyConfirmed: true },
      200,
      env,
    );
  }
  if (row.status === 'failed') {
    throw new WorkerError('This upload was rejected', 409, 'upload_rejected');
  }
  if (row.status === 'pending_delete' || row.status === 'deleted') {
    throw new WorkerError('This media was removed', 410, 'media_removed');
  }
  if (row.status !== 'pending_upload') {
    throw new WorkerError(`Unexpected media status: ${row.status}`, 409, 'invalid_state');
  }

  const r2Object = await env.MEDIA_BUCKET.head(row.object_key);
  if (!r2Object) {
    // The bytes have not arrived: an interrupted or never-started upload.
    // Nothing is marked failed — the app uploads again under the same id.
    throw new WorkerError('The upload has not arrived', 409, 'upload_incomplete');
  }
  const offerType = OFFER_MEDIA_TYPES[row.content_type];
  if (r2Object.size > offerType.maxBytes) {
    await rejectInvalidUpload(
      row,
      userId,
      env,
      'R2 object size is invalid',
      422,
      offerType.mediaType === 'video' ? 'video_too_large' : 'image_too_large',
    );
  }
  if (r2Object.size < 1) {
    await rejectInvalidUpload(row, userId, env, 'R2 object size is invalid', 422, 'unsupported_media_type');
  }

  const signatureObject = await env.MEDIA_BUCKET.get(row.object_key, {
    range: { offset: 0, length: SIGNATURE_BYTES_TO_READ },
  });
  if (!signatureObject) {
    throw new WorkerError('The upload has not arrived', 409, 'upload_incomplete');
  }
  const signatureBytes = new Uint8Array(await signatureObject.arrayBuffer());
  const detectedContentType = detectOfferMediaMimeFromBytes(signatureBytes);
  const observedContentType = r2Object.httpMetadata?.contentType ?? null;
  if (
    !detectedContentType ||
    detectedContentType !== row.content_type ||
    (observedContentType !== null && observedContentType !== row.content_type)
  ) {
    await rejectInvalidUpload(
      row,
      userId,
      env,
      'Uploaded media type does not match authorized metadata',
      422,
      'media_type_mismatch',
    );
  }

  // A video's real duration is measured from the uploaded bytes themselves.
  // The app checks this too, but a client check is a courtesy, not a rule: the
  // only enforcement that binds every caller is this one.
  let durationMs = null;
  if (offerType.mediaType === 'video') {
    durationMs = await readVideoDurationMs(row.object_key, r2Object.size, env);
    if (durationMs === null) {
      await rejectInvalidUpload(
        row,
        userId,
        env,
        'Video duration could not be read',
        422,
        'unsupported_media_type',
      );
    }
    if (durationMs > MAX_VIDEO_DURATION_MS + VIDEO_DURATION_TOLERANCE_MS) {
      await rejectInvalidUpload(row, userId, env, 'Video is longer than the limit', 422, 'video_too_long');
    }
  }

  const attach = await attachParentMedia(
    parent,
    {
      userId,
      parentId,
      mediaObjectId,
      size: r2Object.size,
      contentType: observedContentType || detectedContentType,
      durationMs,
    },
    env,
  );
  switch (attach.outcome) {
    case 'attached':
    case 'already_attached':
      return corsResponse({ [parent.idField]: parentId, mediaObjectId, ordinal: attach.ordinal }, 200, env);
    case 'limit_reached':
      return rejectInvalidUpload(row, userId, env, `${parent.title} media limit reached`, 409, parent.limitCode);
    case parent.notFoundCode:
      throw new WorkerError(`${parent.title} not found or not owned by user`, 404, parent.notFoundCode);
    default:
      throw new WorkerError('Media could not be attached', 409, 'invalid_state');
  }
}

/**
 * Attaches a validated upload to its parent record and marks it ready: one
 * call to the parent's service-role-only database function
 * (`confirm_offer_media_upload` / `confirm_owner_media_upload`), which does
 * both in a single transaction under a lock on the parent row. It also
 * enforces the parent's item limit (counting ready media in this bucket) and
 * assigns the next position, so there is no "attached but not ready" state and
 * no count-then-insert race. Idempotent: an attached item reports
 * `already_attached`. The parent-not-found outcome is `offer_not_found` /
 * `owner_not_found`.
 */
async function attachParentMedia(parent, { userId, parentId, mediaObjectId, size, contentType, durationMs }, env) {
  const res = await supabaseServiceFetch(
    env,
    'POST',
    parent.confirmRpc,
    {
      p_user_id: userId,
      [parent.rpcParentParam]: parentId,
      p_media_id: mediaObjectId,
      p_bucket: env.R2_BUCKET_NAME,
      p_max_items: parent.maxItems,
      p_observed_size: size,
      p_observed_content_type: contentType,
      p_duration_ms: durationMs,
    },
    { preferRepresentation: true },
  );
  if (!res.ok) {
    // Nothing is marked failed: the row stays pending and a retried confirm
    // repeats this same idempotent step.
    throw new WorkerError(`Failed to attach ${parent.noun} media`, 502);
  }
  const rows = await res.json();
  const result = Array.isArray(rows) ? rows[0] : rows;
  return { outcome: result?.outcome ?? null, ordinal: result?.media_ordinal ?? null };
}

/**
 * The duration of an ISO base-media video (MP4/MOV/3GP) in milliseconds, read
 * from its `moov > mvhd` header, or null when it cannot be determined.
 *
 * Deliberately reads only box headers and one small window around `mvhd`,
 * never the media data: a 100 MB video costs a handful of ranged reads of a
 * few hundred bytes. Failing to parse returns null and the caller fails
 * closed — a file whose structure cannot be read is not accepted.
 */
async function readVideoDurationMs(objectKey, objectSize, env) {
  try {
    let offset = 0;
    for (let step = 0; step < MAX_BOX_WALK_STEPS && offset + 8 <= objectSize; step += 1) {
      const header = await readBytes(objectKey, offset, BOX_HEADER_BYTES, env);
      if (!header || header.length < 8) return null;

      const type = String.fromCharCode(header[4], header[5], header[6], header[7]);
      let size = readUint32(header, 0);
      let headerSize = 8;
      if (size === 1) {
        if (header.length < 16) return null;
        // 64-bit size: the high word is only relevant for boxes far larger
        // than anything accepted here, so a set high word means "past the end".
        if (readUint32(header, 8) !== 0) return null;
        size = readUint32(header, 12);
        headerSize = 16;
      } else if (size === 0) {
        size = objectSize - offset; // extends to end of file
      }
      if (size < headerSize) return null;

      if (type === 'moov') {
        const moov = await readBytes(objectKey, offset + headerSize, Math.min(size - headerSize, MOOV_SCAN_BYTES), env);
        return moov ? parseMvhdDurationMs(moov) : null;
      }
      offset += size;
    }
    return null;
  } catch (error) {
    console.error('[r2-profile-upload] video duration read failed', error);
    return null;
  }
}

/** The duration in [moovBytes], found by locating its `mvhd` child. */
function parseMvhdDurationMs(moovBytes) {
  for (let i = 0; i + 4 <= moovBytes.length; i += 1) {
    if (
      moovBytes[i] !== 0x6d || // m
      moovBytes[i + 1] !== 0x76 || // v
      moovBytes[i + 2] !== 0x68 || // h
      moovBytes[i + 3] !== 0x64 // d
    ) {
      continue;
    }
    const body = i + 4;
    if (body >= moovBytes.length) return null;
    const version = moovBytes[body];
    // version/flags (4), then creation and modification times, timescale,
    // duration — 32-bit fields in version 0, 64-bit times in version 1.
    const timescaleAt = body + 4 + (version === 1 ? 16 : 8);
    if (version === 1) {
      if (timescaleAt + 12 > moovBytes.length) return null;
      const timescale = readUint32(moovBytes, timescaleAt);
      if (readUint32(moovBytes, timescaleAt + 4) !== 0) return null; // implausibly long
      const duration = readUint32(moovBytes, timescaleAt + 8);
      return timescale > 0 ? Math.round((duration / timescale) * 1000) : null;
    }
    if (timescaleAt + 8 > moovBytes.length) return null;
    const timescale = readUint32(moovBytes, timescaleAt);
    const duration = readUint32(moovBytes, timescaleAt + 4);
    if (timescale === 0 || duration === 0xffffffff) return null;
    return Math.round((duration / timescale) * 1000);
  }
  return null;
}

async function readBytes(objectKey, offset, length, env) {
  if (length <= 0) return null;
  const part = await env.MEDIA_BUCKET.get(objectKey, { range: { offset, length } });
  if (!part) return null;
  return new Uint8Array(await part.arrayBuffer());
}

function readUint32(bytes, offset) {
  return (
    ((bytes[offset] << 24) >>> 0) +
    (bytes[offset + 1] << 16) +
    (bytes[offset + 2] << 8) +
    bytes[offset + 3]
  );
}

/**
 * Refuses an authorize when the parent record (Offer or Owner) already holds,
 * or is currently receiving, its item limit: its ready media in this bucket
 * plus this account's still-pending uploads for it (other than
 * [excludeMediaId], the item being authorized) that are younger than the
 * abandoned-upload cutoff, so an interrupted upload stops counting once it is
 * old enough to be cleaned up rather than blocking the record forever.
 *
 * Only this bucket's media is counted, which keeps environments apart where
 * they share one database: staging test media never fills a production Offer.
 */
async function assertParentMediaCapacity(parent, parentId, userId, env, excludeMediaId) {
  const linksRes = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/${parent.linkTable}?${parent.linkColumn}=eq.${encodeURIComponent(parentId)}&select=media_id,media_objects(bucket,status)`,
  );
  if (!linksRes.ok) throw new WorkerError(`Failed to read ${parent.noun} media`, 502);
  const ready = ((await linksRes.json()) ?? []).filter(
    (link) => link.media_objects?.bucket === env.R2_BUCKET_NAME && link.media_objects?.status === 'ready',
  ).length;

  const prefix = parentKeyPrefix(parent, userId, parentId);
  const pendingRes = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/media_objects?owner_id=eq.${encodeURIComponent(userId)}&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload&object_key=like.${encodeURIComponent(prefix)}*&select=id,created_at`,
  );
  if (!pendingRes.ok) throw new WorkerError(`Failed to read pending ${parent.noun} media`, 502);
  const cutoff = Date.now() - PENDING_CLEANUP_AGE_MS;
  const inFlight = ((await pendingRes.json()) ?? []).filter((pending) => {
    if (pending.id === excludeMediaId) return false;
    const createdAt = Date.parse(pending.created_at);
    return Number.isNaN(createdAt) || createdAt > cutoff;
  }).length;

  if (ready + inFlight >= parent.maxItems) {
    throw new WorkerError(`${parent.title} media limit reached`, 409, parent.limitCode);
  }
}

/**
 * The parent record's ready media, each with a fresh short-lived signed GET:
 * `GET /offer-media?offerId=` or `GET /owner-media?ownerRecordId=`.
 */
async function handleMediaList(request, env, parent) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const parentId = requireUuid(new URL(request.url).searchParams.get(parent.idField), parent.idField);

  await assertOwnsParent(parent, parentId, userId, env);

  const linksRes = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/${parent.linkTable}?${parent.linkColumn}=eq.${encodeURIComponent(parentId)}&select=media_id,role,ordinal,media_objects(id,bucket,object_key,status,content_type,duration_ms)&order=ordinal.asc`,
  );
  if (!linksRes.ok) throw new WorkerError(`Failed to read ${parent.noun} media`, 502);
  const links = (await linksRes.json()) ?? [];

  const media = [];
  for (const link of links) {
    const object = link.media_objects;
    if (!object || object.status !== 'ready') continue;
    if (object.bucket !== env.R2_BUCKET_NAME || !isExpectedParentObjectKey(parent, object, userId, parentId)) continue;
    const url = await createPresignedR2Url({
      env,
      method: 'GET',
      objectKey: object.object_key,
      expiresInSeconds: GET_URL_TTL_SECONDS,
    });
    media.push({
      mediaObjectId: object.id,
      role: link.role,
      ordinal: link.ordinal,
      contentType: object.content_type,
      mediaType: OFFER_MEDIA_TYPES[object.content_type].mediaType,
      durationMs: object.duration_ms ?? null,
      url,
    });
  }

  return corsResponse(
    { [parent.idField]: parentId, media, expiresInSeconds: GET_URL_TTL_SECONDS },
    200,
    env,
    { 'Cache-Control': 'no-store' },
  );
}

/**
 * Removes one media item from a parent record (Offer or Owner) the caller
 * owns: `POST /offer-media/remove` or `POST /owner-media/remove`. Idempotent.
 *
 * - Never attached (`pending_upload` or `failed`): the row and any bytes that
 *   arrived are withdrawn. This is also how the app cancels a queued upload
 *   and frees the place it reserved.
 * - Ready: marked `pending_delete` first, which on its own takes it out of the
 *   listing and the limit; then unlinked, its R2 object deleted and the row
 *   kept as a `deleted` tombstone. A step that does not finish here is
 *   finished by the scheduled sweep, and the response says so.
 * - Already removed, or no such media for this account: success, and nothing
 *   is revealed about media the caller does not own.
 * - Media of the same account under a different parent (another Offer, or an
 *   Offer's media sent to the Owner route): refused as `media_mismatch`.
 */
async function handleMediaRemove(request, env, parent) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const parentId = requireUuid(body[parent.idField], parent.idField);
  const mediaObjectId = requireUuid(body.mediaObjectId, 'mediaObjectId');

  await assertOwnsParent(parent, parentId, userId, env);
  await assertSubscriptionAllowsMediaChange(env, userId, subscriptionSectionOf(parent), parentId, mediaObjectId);
  const ids = { [parent.idField]: parentId, mediaObjectId };

  // Every write below is guarded by the status it expects, so a concurrent
  // confirm can never be undone; if the row changed underneath, it is read
  // once more and handled in its new state.
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const row = await findOwnedMedia(mediaObjectId, userId, env);
    if (!row || row.status === 'deleted') {
      return removalResponse(env, { ...ids, alreadyRemoved: true });
    }
    if (row.bucket !== env.R2_BUCKET_NAME || !isExpectedParentObjectKey(parent, row, userId, parentId)) {
      throw new WorkerError(`Media object does not belong to this ${parent.noun}`, 409, 'media_mismatch');
    }
    if (row.status === 'pending_upload' || row.status === 'failed') {
      // Row first: once it is gone no confirm can attach it, so deleting the
      // bytes afterwards can never leave a ready item without its object.
      if (await deleteMediaRowIfStatus(row.id, row.status, env)) {
        const objectDeleted = await bestEffortDeleteObject(row.object_key, env);
        return removalResponse(env, { ...ids, ...(objectDeleted ? {} : { cleanupPending: true }) });
      }
      continue;
    }
    if (row.status === 'ready') {
      if (await markMediaPendingDelete(row.id, 'ready', env)) {
        return removalResponse(env, { ...ids, ...(await completeMediaRemoval(parent, row, env)) });
      }
      continue;
    }
    if (row.status === 'pending_delete') {
      return removalResponse(env, {
        ...ids,
        alreadyRemoved: true,
        ...(await completeMediaRemoval(parent, row, env)),
      });
    }
    throw new WorkerError(`Unexpected media status: ${row.status}`, 409, 'invalid_state');
  }
  throw new WorkerError('Media changed during removal; try again', 409, 'invalid_state');
}

function quotationRole(value) {
  if (typeof value !== 'string' || !Object.hasOwn(QUOTATION_ROLE_COLUMNS, value)) {
    throw new WorkerError('Invalid quotation media role', 400, 'invalid_request');
  }
  return value;
}

function expectedQuotationMediaId(body) {
  if (!Object.hasOwn(body, 'expectedMediaId')) {
    throw new WorkerError('expectedMediaId is required', 400, 'invalid_request');
  }
  return body.expectedMediaId === null ? null : requireUuid(body.expectedMediaId, 'expectedMediaId');
}

function quotationObjectKey(userId, quotationId, role, mediaId, contentType) {
  const extension = QUOTATION_MEDIA_TYPES[role]?.[contentType]?.extension;
  return extension
    ? `profiles/${userId}/quotations/${quotationId}/${role}/${mediaId}.${extension}`
    : null;
}

function isExpectedQuotationObject(row, userId, quotationId, role) {
  return row.object_key === quotationObjectKey(userId, quotationId, role, row.id, row.content_type);
}

function quotationKeyIdentity(row) {
  if (!row) return null;
  const parts = typeof row.object_key === 'string' ? row.object_key.split('/') : [];
  if (parts.length !== 6 || parts[0] !== 'profiles' ||
      parts[2] !== 'quotations' || !MEDIA_ID_PATTERN.test(parts[1]) ||
      !MEDIA_ID_PATTERN.test(parts[3]) || !Object.hasOwn(QUOTATION_ROLE_COLUMNS, parts[4]) ||
      row.object_key !== quotationObjectKey(parts[1], parts[3], parts[4], row.id, row.content_type)) {
    return null;
  }
  return { userId: parts[1], quotationId: parts[3], role: parts[4] };
}

async function loadOwnedQuotation(quotationId, userId, env) {
  const res = await supabaseServiceFetch(env, 'GET',
    `/rest/v1/quotations?id=eq.${encodeURIComponent(quotationId)}&owner_id=eq.${encodeURIComponent(userId)}` +
    '&deleted_at=is.null&select=id,office_logo_media_id,pdf_media_id');
  if (!res.ok) throw new WorkerError('Failed to verify quotation ownership', 502);
  const row = (await res.json())?.[0];
  if (!row) throw new WorkerError('Quotation not found or not owned by user', 404, 'quotation_not_found');
  return row;
}

function quotationCleanupScope(userId, quotationId, role) {
  const prefix = `profiles/${userId}/quotations/${quotationId}/${role}/`;
  return {
    keyFilter: `&object_key=like.${encodeURIComponent(prefix)}*`,
    includes: (row) => isExpectedQuotationObject(row, userId, quotationId, role),
  };
}

async function cleanupAbandonedQuotationPending(userId, quotationId, role, env) {
  const scope = quotationCleanupScope(userId, quotationId, role);
  try {
    const res = await supabaseServiceFetch(env, 'GET',
      `/rest/v1/media_objects?owner_id=eq.${encodeURIComponent(userId)}` +
      `&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload` +
      `${scope.keyFilter}&select=id,bucket,object_key,content_type,status,created_at` +
      '&order=created_at.asc&limit=10');
    if (!res.ok) return;
    const cutoff = Date.now() - PENDING_CLEANUP_AGE_MS;
    for (const row of (await res.json()) ?? []) {
      if (!scope.includes(row) || Date.parse(row.created_at) > cutoff) continue;
      // A status CAS wins over a racing confirm before any R2 bytes are
      // removed. The tombstone remains retryable if R2 deletion fails.
      if (await markMediaPendingDelete(row.id, 'pending_upload', env)) {
        await completeQuotationMediaRemoval({ ...row, status: 'pending_delete' }, env);
      }
    }
  } catch (_) {
    console.error('[quotation-media] abandoned upload cleanup failed');
  }
}

async function handleQuotationAuthorize(request, env) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const quotationId = requireUuid(body.quotationId, 'quotationId');
  const role = quotationRole(body.role);
  const expectedMediaId = expectedQuotationMediaId(body);
  const requestedId = body.mediaObjectId == null ? null : requireUuid(body.mediaObjectId, 'mediaObjectId');
  const type = QUOTATION_MEDIA_TYPES[role][body.contentType];
  if (!type) throw new WorkerError('Unsupported content type', 400, 'unsupported_media_type');
  if (!Number.isInteger(body.contentLength) || body.contentLength < 1 || body.contentLength > type.maxBytes) {
    throw new WorkerError('Invalid quotation media size', 400, 'media_too_large');
  }
  const quotation = await loadOwnedQuotation(quotationId, userId, env);
  await assertSubscriptionAllowsMediaChange(env, userId, 'quotations', quotationId, requestedId);
  if (quotation[QUOTATION_ROLE_COLUMNS[role].column] !== expectedMediaId) {
    throw new WorkerError('Quotation media changed', 409, 'stale_replacement');
  }
  await cleanupAbandonedQuotationPending(userId, quotationId, role, env);
  const mediaObjectId = requestedId ?? crypto.randomUUID();
  const objectKey = quotationObjectKey(userId, quotationId, role, mediaObjectId, body.contentType);
  const upload = {
    userId, mediaObjectId, contentType: body.contentType,
    contentLength: body.contentLength, objectKey, offerType: type,
  };
  if (requestedId) {
    const existing = await findMediaById(requestedId, env);
    if (existing) return resumeQuotationUpload(existing, upload, quotation, role, env);
  }
  const inserted = await supabaseServiceFetch(env, 'POST', '/rest/v1/media_objects', {
    id: mediaObjectId, owner_id: userId, bucket: env.R2_BUCKET_NAME,
    object_key: objectKey, media_type: type.mediaType,
    content_type: body.contentType, size_bytes: body.contentLength,
    original_file_name: sanitizeOriginalFileName(body.originalFileName),
    status: 'pending_upload',
  });
  if (!inserted.ok) {
    if (requestedId && inserted.status === 409) {
      const raced = await findMediaById(requestedId, env);
      if (raced) return resumeQuotationUpload(raced, upload, quotation, role, env);
    }
    throw new WorkerError('Failed to create pending quotation media', 502);
  }
  return signMediaUpload(upload, env, { createdNow: true });
}

async function resumeQuotationUpload(row, upload, quotation, role, env) {
  if (row.owner_id !== upload.userId) {
    throw new WorkerError('Media id is not available', 409, 'media_id_conflict');
  }
  if (row.bucket !== env.R2_BUCKET_NAME || row.object_key !== upload.objectKey ||
      row.content_type !== upload.contentType ||
      row.media_type !== upload.offerType.mediaType) {
    throw new WorkerError('Media id was used for another upload', 409, 'idempotency_mismatch');
  }
  if (row.status === 'pending_upload') {
    if (Number(row.size_bytes) !== upload.contentLength) {
      throw new WorkerError('Media size changed', 409, 'idempotency_mismatch');
    }
    return signMediaUpload(upload, env, { createdNow: false });
  }
  if (row.status === 'ready' &&
      quotation[QUOTATION_ROLE_COLUMNS[role].column] === row.id &&
      await findQuotationLink(quotation.id, row.id, role, env)) {
    return corsResponse({ status: 'ready', mediaObjectId: row.id,
      objectKey: row.object_key, mediaType: upload.offerType.mediaType },
    200, env, { 'Cache-Control': 'no-store' });
  }
  throw new WorkerError('Media id cannot be resumed', 409, 'invalid_state');
}

async function findQuotationLink(quotationId, mediaId, role, env) {
  const res = await supabaseServiceFetch(env, 'GET',
    `/rest/v1/quotation_media?quotation_id=eq.${encodeURIComponent(quotationId)}` +
    `&media_id=eq.${encodeURIComponent(mediaId)}` +
    `&role=eq.${QUOTATION_ROLE_COLUMNS[role].linkRole}&ordinal=eq.0&select=media_id`);
  if (!res.ok) throw new WorkerError('Failed to read quotation media link', 502);
  return Boolean((await res.json())?.[0]);
}

function detectQuotationMime(bytes, role) {
  if (role === 'office_logo') return detectImageMimeFromBytes(bytes);
  if (bytes.length < 8 || bytes[0] !== 0x25 || bytes[1] !== 0x50 ||
      bytes[2] !== 0x44 || bytes[3] !== 0x46 || bytes[4] !== 0x2d ||
      (bytes[5] !== 0x31 && bytes[5] !== 0x32) || bytes[6] !== 0x2e ||
      bytes[7] < 0x30 || bytes[7] > 0x39) return null;
  return 'application/pdf';
}

async function rejectInvalidQuotationUpload(row, userId, env, reason, code) {
  const marked = await supabaseServiceFetch(env, 'PATCH',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(row.id)}` +
    `&owner_id=eq.${encodeURIComponent(userId)}` +
    `&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload`,
    { status: 'failed' }, { preferRepresentation: true });
  if (!marked.ok) throw new WorkerError('Failed to reject invalid quotation upload', 502);
  if ((await marked.json()).length !== 1) {
    // A concurrent confirm or cancellation won the status CAS. In particular,
    // never delete bytes that could now be attached to a live Quotation.
    throw new WorkerError('Quotation media changed during verification', 409, 'invalid_state');
  }
  await bestEffortDeleteObject(row.object_key, env);
  throw new WorkerError(reason, 422, code);
}

async function handleQuotationConfirm(request, env) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const quotationId = requireUuid(body.quotationId, 'quotationId');
  const role = quotationRole(body.role);
  const mediaObjectId = requireUuid(body.mediaObjectId, 'mediaObjectId');
  const expectedMediaId = expectedQuotationMediaId(body);
  const quotation = await loadOwnedQuotation(quotationId, userId, env);
  const row = await findOwnedMedia(mediaObjectId, userId, env);
  if (!row) throw new WorkerError('Media not found', 404, 'media_not_found');
  const type = QUOTATION_MEDIA_TYPES[role][row.content_type];
  if (row.bucket !== env.R2_BUCKET_NAME || !type || row.media_type !== type.mediaType ||
      !isExpectedQuotationObject(row, userId, quotationId, role)) {
    throw new WorkerError('Media does not match quotation and role', 409, 'media_mismatch');
  }
  if (row.status === 'ready' &&
      quotation[QUOTATION_ROLE_COLUMNS[role].column] === mediaObjectId &&
      await findQuotationLink(quotationId, mediaObjectId, role, env)) {
    return corsResponse({ quotationId, role, mediaObjectId, alreadyConfirmed: true }, 200, env);
  }
  if (quotation[QUOTATION_ROLE_COLUMNS[role].column] !== expectedMediaId) {
    throw new WorkerError('Quotation media changed', 409, 'stale_replacement');
  }
  if (row.status !== 'pending_upload') {
    throw new WorkerError('Media upload cannot be confirmed', 409, 'invalid_state');
  }
  const object = await env.MEDIA_BUCKET.head(row.object_key);
  if (!object) throw new WorkerError('Upload has not arrived', 409, 'upload_incomplete');
  if (object.size < 1 || object.size > type.maxBytes) {
    return rejectInvalidQuotationUpload(row, userId, env,
      'R2 object size is invalid', 'media_too_large');
  }
  const signature = await env.MEDIA_BUCKET.get(row.object_key,
    { range: { offset: 0, length: SIGNATURE_BYTES_TO_READ } });
  if (!signature) throw new WorkerError('Upload has not arrived', 409, 'upload_incomplete');
  const detected = detectQuotationMime(new Uint8Array(await signature.arrayBuffer()), role);
  const observed = object.httpMetadata?.contentType ?? null;
  if (detected !== row.content_type ||
      (observed !== null && observed !== row.content_type)) {
    return rejectInvalidQuotationUpload(row, userId, env,
      'Uploaded type does not match authorized metadata', 'media_type_mismatch');
  }
  const resultRes = await supabaseServiceFetch(env, 'POST',
    '/rest/v1/rpc/confirm_quotation_media_upload', {
      p_user_id: userId, p_quotation_id: quotationId, p_media_id: mediaObjectId,
      p_role: role, p_bucket: env.R2_BUCKET_NAME,
      p_expected_media_id: expectedMediaId, p_observed_size: object.size,
      p_observed_content_type: detected,
    }, { preferRepresentation: true });
  if (!resultRes.ok) throw new WorkerError('Failed to bind quotation media', 502);
  const resultRows = await resultRes.json();
  const result = Array.isArray(resultRows) ? resultRows[0] : resultRows;
  if (result?.outcome === 'quotation_not_found') {
    throw new WorkerError('Quotation not found or not owned by user', 404, 'quotation_not_found');
  }
  if (result?.outcome === 'stale_replacement') {
    throw new WorkerError('Quotation media changed', 409, 'stale_replacement');
  }
  if (!['attached', 'already_attached'].includes(result?.outcome)) {
    throw new WorkerError('Media could not be bound', 409, result?.outcome || 'invalid_state');
  }
  let cleanupPending = false;
  if (result.previous_media_id) {
    const old = await findOwnedMedia(result.previous_media_id, userId, env);
    cleanupPending = !old || !isExpectedQuotationObject(old, userId, quotationId, role) ||
      (await completeQuotationMediaRemoval(old, env)).cleanupPending === true;
  }
  return corsResponse({ quotationId, role, mediaObjectId,
    previousMediaId: result.previous_media_id ?? null,
    resultingVersion: result.resulting_version,
    ...(cleanupPending ? { cleanupPending: true } : {}) }, 200, env);
}

async function handleQuotationList(request, env) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const quotationId = requireUuid(new URL(request.url).searchParams.get('quotationId'), 'quotationId');
  const quotation = await loadOwnedQuotation(quotationId, userId, env);
  const media = {};
  for (const role of Object.keys(QUOTATION_ROLE_COLUMNS)) {
    const id = quotation[QUOTATION_ROLE_COLUMNS[role].column];
    if (!id) { media[role] = null; continue; }
    const row = await findOwnedMedia(id, userId, env);
    if (!row || row.status !== 'ready' || row.bucket !== env.R2_BUCKET_NAME ||
        row.media_type !== (role === 'office_logo' ? 'image' : 'pdf') ||
        !isExpectedQuotationObject(row, userId, quotationId, role) ||
        !(await findQuotationLink(quotationId, id, role, env))) {
      throw new WorkerError('Quotation media linkage is unavailable', 409, 'invalid_state');
    }
    media[role] = { mediaObjectId: id, contentType: row.content_type,
      url: await createPresignedR2Url({ env, method: 'GET',
        objectKey: row.object_key, expiresInSeconds: GET_URL_TTL_SECONDS }) };
  }
  return corsResponse({ quotationId, media, expiresInSeconds: GET_URL_TTL_SECONDS },
    200, env, { 'Cache-Control': 'no-store' });
}

async function handleQuotationRemove(request, env) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const quotationId = requireUuid(body.quotationId, 'quotationId');
  const role = quotationRole(body.role);
  const expectedMediaId = expectedQuotationMediaId(body);
  const pendingId = body.mediaObjectId == null ? null : requireUuid(body.mediaObjectId, 'mediaObjectId');
  const quotation = await loadOwnedQuotation(quotationId, userId, env);
  await assertSubscriptionAllowsMediaChange(env, userId, 'quotations', quotationId, pendingId);
  if (pendingId) {
    const pending = await findOwnedMedia(pendingId, userId, env);
    if (pending && (pending.bucket !== env.R2_BUCKET_NAME ||
        !isExpectedQuotationObject(pending, userId, quotationId, role))) {
      throw new WorkerError('Media does not match quotation and role', 409, 'media_mismatch');
    }
    if ((pending?.status === 'pending_upload' || pending?.status === 'failed') &&
        quotation[QUOTATION_ROLE_COLUMNS[role].column] === expectedMediaId) {
      if (await markMediaPendingDelete(pendingId, pending.status, env)) {
        const cleanup = await completeQuotationMediaRemoval({ ...pending, status: 'pending_delete' }, env);
        return removalResponse(env, { quotationId, role, mediaObjectId: pendingId,
          ...(cleanup.cleanupPending ? { cleanupPending: true } : {}) });
      }
    }
    if (pending?.status === 'pending_delete') {
      const cleanup = await completeQuotationMediaRemoval(pending, env);
      return removalResponse(env, { quotationId, role, mediaObjectId: pendingId,
        alreadyRemoved: true, ...(cleanup.cleanupPending ? { cleanupPending: true } : {}) });
    }
    if (pending?.status === 'deleted' || !pending) {
      return removalResponse(env, { quotationId, role, mediaObjectId: pendingId, alreadyRemoved: true });
    }
    if (pendingId !== quotation[QUOTATION_ROLE_COLUMNS[role].column]) {
      throw new WorkerError('Quotation media changed', 409, 'stale_replacement');
    }
  }
  const res = await supabaseServiceFetch(env, 'POST', '/rest/v1/rpc/remove_quotation_media', {
    p_user_id: userId, p_quotation_id: quotationId, p_role: role,
    p_bucket: env.R2_BUCKET_NAME, p_expected_media_id: expectedMediaId,
  }, { preferRepresentation: true });
  if (!res.ok) throw new WorkerError('Failed to remove quotation media', 502);
  const rows = await res.json();
  const result = Array.isArray(rows) ? rows[0] : rows;
  if (result?.outcome === 'stale_replacement') {
    throw new WorkerError('Quotation media changed', 409, 'stale_replacement');
  }
  if (result?.outcome === 'quotation_not_found') {
    throw new WorkerError('Quotation not found or not owned by user', 404, 'quotation_not_found');
  }
  if (!['removed', 'already_removed'].includes(result?.outcome)) {
    throw new WorkerError('Media could not be removed', 409, result?.outcome || 'invalid_state');
  }
  let cleanupPending = false;
  if (result.previous_media_id) {
    const old = await findOwnedMedia(result.previous_media_id, userId, env);
    cleanupPending = !old || !isExpectedQuotationObject(old, userId, quotationId, role) ||
      (await completeQuotationMediaRemoval(old, env)).cleanupPending === true;
  }
  return removalResponse(env, { quotationId, role,
    previousMediaId: result.previous_media_id,
    resultingVersion: result.resulting_version,
    ...(cleanupPending ? { cleanupPending: true } : {}) });
}

/** Finalizes a retired Quotation object. A soft-deleted quotation can still
 * hold its pointer when the seven-day sweep begins; clear that pointer only
 * while the quotation remains deleted and points at this exact object. */
async function completeQuotationMediaRemoval(row, env) {
  const identity = quotationKeyIdentity(row);
  if (!identity || row.bucket !== env.R2_BUCKET_NAME || row.status !== 'pending_delete') {
    return { cleanupPending: true };
  }
  const { userId, quotationId, role } = identity;
  const column = QUOTATION_ROLE_COLUMNS[role].column;
  try {
    const linked = await supabaseServiceFetch(env, 'GET',
      `/rest/v1/quotation_media?media_id=eq.${encodeURIComponent(row.id)}` +
      '&select=quotation_id,role');
    if (!linked.ok) return { cleanupPending: true };
    const links = await linked.json();
    if (links.some((link) => link.quotation_id !== quotationId ||
        link.role !== QUOTATION_ROLE_COLUMNS[role].linkRole)) {
      return { cleanupPending: true };
    }
    const quoteRes = await supabaseServiceFetch(env, 'GET',
      `/rest/v1/quotations?id=eq.${encodeURIComponent(quotationId)}` +
      `&select=id,owner_id,deleted_at,${column}`);
    if (!quoteRes.ok) return { cleanupPending: true };
    const quote = (await quoteRes.json())?.[0];
    if (quote && quote.owner_id !== userId) return { cleanupPending: true };
    if (quote?.[column] === row.id) {
      if (!quote.deleted_at) return { cleanupPending: true };
      const cleared = await supabaseServiceFetch(env, 'PATCH',
        `/rest/v1/quotations?id=eq.${encodeURIComponent(quotationId)}` +
        `&owner_id=eq.${encodeURIComponent(userId)}` +
        `&${column}=eq.${encodeURIComponent(row.id)}&deleted_at=not.is.null`,
        { [column]: null }, { preferRepresentation: true });
      if (!cleared.ok || (await cleared.json()).length !== 1) return { cleanupPending: true };
    }
    return await completeMediaRemoval(MEDIA_PARENTS.quotation, row, env);
  } catch (_) {
    return { cleanupPending: true };
  }
}

// ---------------------------------------------------------------------------
// Land / plot plans: ONE dedicated plan per Offer or Owner record.
//
//   POST <prefix>/authorize  reserve an upload for the candidate
//   POST <prefix>/confirm    verify the bytes, then switch the plan to it
//   GET  <prefix>            the current plan with a short-lived signed read
//   POST <prefix>/remove     cancel a candidate, or remove the current plan
//
// <prefix> is /offer-plan (field `offerId`) or /owner-plan (`ownerRecordId`);
// both run the same handlers against their own PLAN_PARENTS entry, so neither
// can reach the other's objects: every check compares a row's key with the
// parent's own segment and id. Every handler starts with
// verifySupabaseTokenAndGetUserId, which includes the Single Active Device
// gate.
//
// `expectedMediaId` (null for "no plan") is what the caller believes the plan
// is. The server refuses with `stale_replacement` when it is not, and the
// database function repeats the check under a row lock, so an older operation
// can never overwrite a newer one.
// ---------------------------------------------------------------------------

/** `expectedMediaId` is required (null when the caller believes there is no plan). */
function expectedPlanMediaId(body) {
  if (!Object.hasOwn(body, 'expectedMediaId')) {
    throw new WorkerError('expectedMediaId is required', 400, 'invalid_request');
  }
  return body.expectedMediaId === null ? null : requireUuid(body.expectedMediaId, 'expectedMediaId');
}

function planMediaType(contentType) {
  return typeof contentType === 'string' && Object.hasOwn(PLAN_MEDIA_TYPES, contentType)
    ? PLAN_MEDIA_TYPES[contentType]
    : null;
}

function planTooLargeCode(type) {
  return type.kind === 'image' ? 'image_too_large' : 'document_too_large';
}

function planKeyPrefix(plan, userId, parentId) {
  return `profiles/${userId}/${plan.keySegment}/${parentId}/`;
}

function planObjectKey(plan, userId, parentId, mediaId, contentType) {
  const type = planMediaType(contentType);
  return type ? `${planKeyPrefix(plan, userId, parentId)}${mediaId}.${type.extension}` : null;
}

function isExpectedPlanObject(plan, row, userId, parentId) {
  return row.object_key === planObjectKey(plan, userId, parentId, row.id, row.content_type);
}

/** The plan kind, account and parent a media row's own key names, or null. */
function planKeyIdentity(row) {
  if (!row || typeof row.object_key !== 'string') return null;
  const parts = row.object_key.split('/');
  if (parts.length !== 5 || parts[0] !== 'profiles' ||
      !MEDIA_ID_PATTERN.test(parts[1]) || !MEDIA_ID_PATTERN.test(parts[3])) {
    return null;
  }
  const plan = Object.values(PLAN_PARENTS).find((candidate) => candidate.keySegment === parts[2]);
  if (!plan || row.object_key !== planObjectKey(plan, parts[1], parts[3], row.id, row.content_type)) {
    return null;
  }
  return { plan, userId: parts[1], parentId: parts[3] };
}

/** The live parent record [userId] owns, with its current plan pointer. */
async function loadOwnedPlanParent(plan, parentId, userId, env) {
  const res = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/${plan.table}?id=eq.${encodeURIComponent(parentId)}&owner_id=eq.${encodeURIComponent(userId)}` +
      '&deleted_at=is.null&select=id,plan_media_id',
  );
  if (!res.ok) throw new WorkerError(`Failed to verify ${plan.noun} ownership`, 502);
  const row = (await res.json())?.[0];
  if (!row) throw new WorkerError(`${plan.title} not found or not owned by user`, 404, plan.notFoundCode);
  return row;
}

/** [userId]'s media row with everything the plan answers need, or null. */
async function findPlanMedia(mediaObjectId, userId, env) {
  const res = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&owner_id=eq.${encodeURIComponent(userId)}` +
      '&select=id,bucket,object_key,status,media_type,content_type,size_bytes,original_file_name',
  );
  if (!res.ok) throw new WorkerError('Failed to load media object', 502);
  return (await res.json())?.[0] ?? null;
}

async function handlePlanAuthorize(request, env, plan) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const parentId = requireUuid(body[plan.idField], plan.idField);
  const expectedMediaId = expectedPlanMediaId(body);
  // The app's own id for this upload makes authorize idempotent: a retry of the
  // same logical upload resumes the same row and key, never a second object.
  const requestedId = body.mediaObjectId == null ? null : requireUuid(body.mediaObjectId, 'mediaObjectId');
  const { contentType, contentLength } = body;
  const type = planMediaType(contentType);
  if (!type) throw new WorkerError('Unsupported content type', 400, 'unsupported_media_type');
  if (!Number.isInteger(contentLength) || contentLength < 1 || contentLength > type.maxBytes) {
    throw new WorkerError(
      `contentLength must be an integer between 1 and ${type.maxBytes} bytes`,
      400,
      planTooLargeCode(type),
    );
  }

  const parent = await loadOwnedPlanParent(plan, parentId, userId, env);
  await assertSubscriptionAllowsMediaChange(env, userId, subscriptionSectionOf(plan), parentId, requestedId);
  // A retry whose confirm already went through finds this very upload as the
  // plan: it is answered as ready below rather than refused as stale.
  const isThisUpload = requestedId !== null && parent.plan_media_id === requestedId;
  if (parent.plan_media_id !== expectedMediaId && !isThisUpload) {
    throw new WorkerError(`${plan.title} plan changed`, 409, 'stale_replacement');
  }
  await cleanupAbandonedPlanPending(plan, userId, parentId, env);

  const mediaObjectId = requestedId ?? crypto.randomUUID();
  const upload = {
    userId,
    mediaObjectId,
    contentType,
    contentLength,
    offerType: type,
    objectKey: planObjectKey(plan, userId, parentId, mediaObjectId, contentType),
  };
  if (requestedId) {
    const existing = await findMediaById(requestedId, env);
    if (existing) return resumePlanUpload(existing, upload, parent, env);
  }
  await assertPlanPendingCapacity(plan, userId, parentId, env, mediaObjectId);

  const inserted = await supabaseServiceFetch(env, 'POST', '/rest/v1/media_objects', {
    id: mediaObjectId,
    owner_id: userId,
    bucket: env.R2_BUCKET_NAME,
    object_key: upload.objectKey,
    media_type: type.mediaType,
    content_type: contentType,
    size_bytes: contentLength,
    original_file_name: sanitizeOriginalFileName(body.originalFileName),
    status: 'pending_upload',
  });
  if (!inserted.ok) {
    if (requestedId && inserted.status === 409) {
      // A concurrent request for the same id created the row first.
      const raced = await findMediaById(requestedId, env);
      if (raced) return resumePlanUpload(raced, upload, parent, env);
    }
    throw new WorkerError('Failed to create pending plan media', 502);
  }
  return signMediaUpload(upload, env, { createdNow: true, includeObjectKey: false });
}

/**
 * Answers an authorize for an id that already has a `media_objects` row. The id
 * stays bound to the account, plan kind, parent, key and type it was first
 * authorized for; anything else is refused without touching the row.
 */
async function resumePlanUpload(row, upload, parent, env) {
  if (row.owner_id !== upload.userId) {
    throw new WorkerError('Media id is not available', 409, 'media_id_conflict');
  }
  if (
    row.bucket !== env.R2_BUCKET_NAME ||
    row.object_key !== upload.objectKey ||
    row.content_type !== upload.contentType ||
    row.media_type !== upload.offerType.mediaType
  ) {
    throw new WorkerError('Media id was used for another upload', 409, 'idempotency_mismatch');
  }
  switch (row.status) {
    case 'pending_upload':
      if (Number(row.size_bytes) !== upload.contentLength) {
        throw new WorkerError('Media id was used for another upload', 409, 'idempotency_mismatch');
      }
      return signMediaUpload(upload, env, { createdNow: false, includeObjectKey: false });
    case 'ready':
      if (parent.plan_media_id !== row.id) {
        throw new WorkerError('Media is not this plan', 409, 'invalid_state');
      }
      return corsResponse(
        { status: 'ready', mediaObjectId: row.id, mediaType: upload.offerType.mediaType },
        200,
        env,
        { 'Cache-Control': 'no-store' },
      );
    case 'failed':
      throw new WorkerError('This upload was rejected', 409, 'upload_rejected');
    case 'pending_delete':
    case 'deleted':
      throw new WorkerError('This media was removed', 410, 'media_removed');
    default:
      throw new WorkerError(`Unexpected media status: ${row.status}`, 409, 'invalid_state');
  }
}

/** Retires this parent's plan uploads that were never confirmed and are older than the cutoff. */
async function cleanupAbandonedPlanPending(plan, userId, parentId, env) {
  try {
    const res = await supabaseServiceFetch(
      env,
      'GET',
      `/rest/v1/media_objects?owner_id=eq.${encodeURIComponent(userId)}` +
        `&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload` +
        `&object_key=like.${encodeURIComponent(planKeyPrefix(plan, userId, parentId))}*` +
        '&select=id,bucket,object_key,content_type,status,created_at&order=created_at.asc&limit=10',
    );
    if (!res.ok) return;
    const cutoff = Date.now() - PENDING_CLEANUP_AGE_MS;
    for (const row of (await res.json()) ?? []) {
      const createdAt = Date.parse(row.created_at);
      if (!isExpectedPlanObject(plan, row, userId, parentId) || Number.isNaN(createdAt) || createdAt > cutoff) {
        continue;
      }
      // A status CAS wins over a racing confirm before any bytes are removed.
      if (await markMediaPendingDelete(row.id, 'pending_upload', env)) {
        await completePlanMediaRemoval({ ...row, status: 'pending_delete' }, env);
      }
    }
  } catch (_) {
    console.error('[plan-media] abandoned upload cleanup failed');
  }
}

/** Refuses a new reservation while this parent already has the maximum waiting. */
async function assertPlanPendingCapacity(plan, userId, parentId, env, excludeMediaId) {
  const res = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/media_objects?owner_id=eq.${encodeURIComponent(userId)}` +
      `&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload` +
      `&object_key=like.${encodeURIComponent(planKeyPrefix(plan, userId, parentId))}*&select=id,created_at`,
  );
  if (!res.ok) throw new WorkerError(`Failed to read pending ${plan.noun} plan uploads`, 502);
  const cutoff = Date.now() - PENDING_CLEANUP_AGE_MS;
  const inFlight = ((await res.json()) ?? []).filter((pending) => {
    if (pending.id === excludeMediaId) return false;
    const createdAt = Date.parse(pending.created_at);
    return Number.isNaN(createdAt) || createdAt > cutoff;
  }).length;
  if (inFlight >= MAX_PENDING_PLAN_UPLOADS) {
    throw new WorkerError(`Too many ${plan.noun} plan uploads are waiting`, 409, 'plan_upload_limit');
  }
}

/**
 * The real container type of a plan file from its leading bytes, or null.
 * Images use the shared detector (HEIC is not a plan type). A document is
 * recognized by its container: `%PDF-`, the OLE2 compound-file header of a
 * legacy Word file, or a ZIP whose first entry is an Office Open XML part. That
 * is only the container: Excel and PowerPoint use the same two, so a DOC or a
 * DOCX is then proven to be Word by [proveWordDocument].
 */
function detectPlanMimeFromBytes(bytes) {
  const image = detectImageMimeFromBytes(bytes);
  if (image && image !== 'image/heic') return image;
  if (
    bytes.length >= 8 && bytes[0] === 0x25 && bytes[1] === 0x50 && bytes[2] === 0x44 &&
    bytes[3] === 0x46 && bytes[4] === 0x2d && (bytes[5] === 0x31 || bytes[5] === 0x32) &&
    bytes[6] === 0x2e && bytes[7] >= 0x30 && bytes[7] <= 0x39
  ) {
    return 'application/pdf';
  }
  if (
    bytes.length >= 8 && bytes[0] === 0xd0 && bytes[1] === 0xcf && bytes[2] === 0x11 &&
    bytes[3] === 0xe0 && bytes[4] === 0xa1 && bytes[5] === 0xb1 && bytes[6] === 0x1a &&
    bytes[7] === 0xe1
  ) {
    return 'application/msword';
  }
  if (
    bytes.length >= 30 && bytes[0] === 0x50 && bytes[1] === 0x4b && bytes[2] === 0x03 &&
    bytes[3] === 0x04 && (bytes[6] & 0x01) === 0
  ) {
    const nameLength = bytes[26] | (bytes[27] << 8);
    if (nameLength > 0 && 30 + nameLength <= bytes.length) {
      const name = String.fromCharCode(...bytes.slice(30, 30 + nameLength));
      if (
        name === '[Content_Types].xml' || name === '_rels/.rels' ||
        name.startsWith('word/') || name.startsWith('docProps/')
      ) {
        return DOCX_CONTENT_TYPE;
      }
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Proof that a DOC / DOCX plan really is a Word document
// ---------------------------------------------------------------------------
//
// The leading bytes of an OLE2 or ZIP file show a CONTAINER, and Excel and
// PowerPoint use the same two. So before a plan is attached, the stored object
// is inspected for what only Word has: a few small range reads (never the whole
// file) and no dependency.
//
//  * DOCX: the package's root relationship (`_rels/.rels`) must name exactly one
//    main document part that exists in the archive, and `[Content_Types].xml`
//    must give that part the WordprocessingML main content type. A workbook, a
//    presentation, a macro-enabled document and a template each name another.
//  * DOC: the compound file's root directory must hold Word's own stream,
//    `WordDocument`, and none of Excel's `Workbook` / `Book` or PowerPoint's
//    `PowerPoint Document`.
//
// Whatever cannot be read as such, or is malformed, hostile or oversized, is not
// Word: the proof fails closed. A storage error is not a verdict: it propagates,
// so the client retries and a good upload is never discarded for it. The proof
// shows what the file claims to be (which application's document it is); it does
// not parse the document, so a hand-forged Word package or stream still passes.

const WORD_MAIN_CONTENT_TYPE = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml';
const OFFICE_DOCUMENT_RELATIONSHIPS = new Set([
  'http://schemas.openxmlformats.org/officedocument/2006/relationships/officedocument',
  'http://purl.oclc.org/ooxml/officedocument/relationships/officedocument',
]);
// A plan's package metadata is a few kilobytes; anything near these is hostile.
const MAX_PACKAGE_PART_BYTES = 1024 * 1024;
const MAX_ZIP_DIRECTORY_BYTES = 8 * 1024 * 1024;
const MAX_CFB_DIRECTORY_SECTORS = 256;
const MAX_CFB_DIFAT_SECTORS = 32;
// Each read is a request to storage: a real DOCX takes 6, a real DOC a handful.
const MAX_PROOF_READS = 48;
// A compound file's directory, FAT and DIFAT sectors are mostly contiguous, so a
// sector is read together with the ones after it.
const CFB_PREFETCH_SECTORS = 8;
const CFB_SIGNATURE = [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1];
const CFB_END_OF_CHAIN = 0xfffffffe;
const CFB_NO_STREAM = 0xffffffff;

class NotWordDocument extends Error {}
const notWord = () => new NotWordDocument('Not a Word document');

const le16 = (bytes, at) => bytes[at] | (bytes[at + 1] << 8);
const le32 = (bytes, at) => (bytes[at] | (bytes[at + 1] << 8) | (bytes[at + 2] << 16) | (bytes[at + 3] << 24)) >>> 0;

/**
 * Whether the stored object [key] (of [size] bytes, already recognized as
 * [contentType]) really is a Word document. True without reading anything for a
 * type that is not DOC or DOCX, so images and PDFs are unaffected.
 */
export async function proveWordDocument(bucket, key, size, contentType) {
  const isDocx = contentType === DOCX_CONTENT_TYPE;
  if (!isDocx && contentType !== 'application/msword') return true;
  // A range read clamped to the object; a range outside it reads nothing. The
  // number of reads is bounded, so a hostile file cannot make this run on.
  let reads = 0;
  const read = async (offset, length) => {
    const end = Math.min(offset + length, size);
    if (!(offset >= 0) || offset >= end) return new Uint8Array(0);
    if (++reads > MAX_PROOF_READS) throw notWord();
    const object = await bucket.get(key, { range: { offset, length: end - offset } });
    if (!object) throw new WorkerError('The upload has not arrived', 409, 'upload_incomplete');
    return new Uint8Array(await object.arrayBuffer());
  };
  try {
    return isDocx ? await proveDocx(read, size) : await proveDoc(read, size);
  } catch (error) {
    if (error instanceof NotWordDocument) return false;
    throw error;
  }
}

async function proveDocx(read, size) {
  const parts = await readZipDirectory(read, size);
  const contentTypes = await readZipXml(read, size, parts.get('[content_types].xml'));
  const relationships = await readZipXml(read, size, parts.get('_rels/.rels'));

  const mains = xmlElements(relationships, 'Relationship')
    .filter((attributes) =>
      OFFICE_DOCUMENT_RELATIONSHIPS.has(attributes.get('Type')?.toLowerCase()) &&
      attributes.get('TargetMode') !== 'External');
  if (mains.length !== 1) return false;
  const main = packagePartName(mains[0].get('Target'));
  if (!parts.has(main.toLowerCase())) return false;

  return partContentType(contentTypes, main) === WORD_MAIN_CONTENT_TYPE;
}

/**
 * The content type a package gives the part [name] (no leading slash), lower-cased,
 * or null: its own Override, else the Default for its extension, as the Open
 * Packaging Conventions define it (Word writes an Override; .NET's packaging
 * library, and the generators built on it, types the first XML part it writes by
 * the Default). A part given two answers, or none, has none.
 */
function partContentType(contentTypes, name) {
  const overrides = xmlElements(contentTypes, 'Override')
    .filter((attributes) => attributes.get('PartName')?.toLowerCase() === `/${name.toLowerCase()}`);
  if (overrides.length > 0) {
    return overrides.length === 1 ? overrides[0].get('ContentType')?.toLowerCase() ?? null : null;
  }
  const leaf = name.slice(name.lastIndexOf('/') + 1);
  const dot = leaf.lastIndexOf('.');
  if (dot < 0 || dot === leaf.length - 1) return null;
  const defaults = xmlElements(contentTypes, 'Default')
    .filter((attributes) => attributes.get('Extension')?.toLowerCase() === leaf.slice(dot + 1).toLowerCase());
  return defaults.length === 1 ? defaults[0].get('ContentType')?.toLowerCase() ?? null : null;
}

/** The archive's parts by lower-cased name (names that collide are refused). */
async function readZipDirectory(read, size) {
  if (size < 22) throw notWord();
  const tailLength = Math.min(size, 22 + 0xffff);
  const tailStart = size - tailLength;
  const tail = await read(tailStart, tailLength);
  let at = -1;
  for (let i = tail.length - 22; i >= 0; i--) {
    if (le32(tail, i) === 0x06054b50 && i + 22 + le16(tail, i + 20) === tail.length) {
      at = i;
      break;
    }
  }
  if (at < 0) throw notWord();
  const count = le16(tail, at + 10);
  const directorySize = le32(tail, at + 12);
  const directoryOffset = le32(tail, at + 16);
  // One disk, not empty, and not ZIP64 (a plan is far below its limits).
  if (le16(tail, at + 4) !== 0 || le16(tail, at + 6) !== 0 || le16(tail, at + 8) !== count) throw notWord();
  if (count === 0 || count === 0xffff || directorySize === 0xffffffff || directoryOffset === 0xffffffff) throw notWord();
  if (directorySize > MAX_ZIP_DIRECTORY_BYTES || directoryOffset + directorySize > tailStart + at) throw notWord();

  const directory = await read(directoryOffset, directorySize);
  if (directory.length !== directorySize) throw notWord();
  const parts = new Map();
  let p = 0;
  for (let n = 0; n < count; n++) {
    if (p + 46 > directory.length || le32(directory, p) !== 0x02014b50) throw notWord();
    const nameLength = le16(directory, p + 28);
    const next = p + 46 + nameLength + le16(directory, p + 30) + le16(directory, p + 32);
    if (next > directory.length) throw notWord();
    const name = zipName(directory.subarray(p + 46, p + 46 + nameLength));
    // Two parts of one name: readers disagree on which one is real.
    if (parts.has(name.toLowerCase())) throw notWord();
    parts.set(name.toLowerCase(), {
      name,
      flags: le16(directory, p + 8),
      method: le16(directory, p + 10),
      compressed: le32(directory, p + 20),
      uncompressed: le32(directory, p + 24),
      offset: le32(directory, p + 42),
    });
    p = next;
  }
  if (p !== directory.length) throw notWord();
  return parts;
}

function zipName(bytes) {
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch (_) {
    throw notWord();
  }
}

/** One small, plain part of the package as XML text (stored or deflated). */
async function readZipXml(read, size, part) {
  if (!part) throw notWord();
  const { name, flags, method, compressed, uncompressed, offset } = part;
  // Not encrypted; stored or deflated; small, and sized as it says.
  if ((flags & 0x1) !== 0 || (method !== 0 && method !== 8)) throw notWord();
  if (compressed > MAX_PACKAGE_PART_BYTES || uncompressed > MAX_PACKAGE_PART_BYTES) throw notWord();
  if (method === 0 && compressed !== uncompressed) throw notWord();

  const nameLength = new TextEncoder().encode(name).length;
  const local = await read(offset, 30 + nameLength);
  if (local.length !== 30 + nameLength || le32(local, 0) !== 0x04034b50 || le16(local, 26) !== nameLength ||
      zipName(local.subarray(30)) !== name) {
    throw notWord();
  }
  const dataStart = offset + 30 + nameLength + le16(local, 28);
  if (dataStart + compressed > size) throw notWord();
  const data = await read(dataStart, compressed);
  if (data.length !== compressed) throw notWord();
  const bytes = method === 0 ? data : await inflateRaw(data, uncompressed);
  if (bytes.length !== uncompressed) throw notWord();

  let text;
  try {
    text = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch (_) {
    throw notWord();
  }
  // No DTD, entity, CDATA or processing instruction (but the one declaration at
  // the very start): a plain package part has none, and each is a way to make
  // two readers disagree about what the part says.
  if (/<!DOCTYPE|<!ENTITY|<!\[CDATA\[/i.test(text)) throw notWord();
  const body = text.replace(/^<\?xml\s[^>]*\?>/, '');
  if (body.includes('<?')) throw notWord();
  return withoutComments(body);
}

/** Raw deflate, bounded: it must inflate to exactly [length] bytes, never more. */
async function inflateRaw(data, length) {
  const source = new ReadableStream({
    start(controller) {
      controller.enqueue(data);
      controller.close();
    },
  });
  const reader = source.pipeThrough(new DecompressionStream('deflate-raw')).getReader();
  const out = new Uint8Array(length);
  let filled = 0;
  try {
    for (;;) {
      const { value, done } = await reader.read();
      if (done) break;
      if (filled + value.length > length) throw notWord();
      out.set(value, filled);
      filled += value.length;
    }
  } catch (_) {
    await reader.cancel().catch(() => {});
    throw notWord();
  }
  if (filled !== length) throw notWord();
  return out;
}

/**
 * The elements called [name], each as its attributes. One forward pass, and a tag
 * that is not exactly a name, quoted attributes and its end is refused: a hostile
 * part (up to 1 MiB) cannot make a search start over and over, so it cannot make
 * this run on.
 */
function xmlElements(xml, name) {
  const elements = [];
  const attribute = /\s*([A-Za-z_][\w.:-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')/y;
  const tagEnd = /\s*\/?>/y;
  const start = `<${name}`;
  for (let at = xml.indexOf(start); at >= 0;) {
    let i = at + start.length;
    if (/[\w.:-]/.test(xml.charAt(i))) {
      at = xml.indexOf(start, i); // another element: `<Relationships` is not `<Relationship`
      continue;
    }
    const attributes = new Map();
    for (;;) {
      attribute.lastIndex = i;
      const found = attribute.exec(xml);
      if (!found) break;
      if (attributes.has(found[1])) throw notWord();
      attributes.set(found[1], xmlAttributeValue(found[2] ?? found[3]));
      i = attribute.lastIndex;
    }
    tagEnd.lastIndex = i;
    if (!tagEnd.test(xml)) throw notWord();
    elements.push(attributes);
    at = xml.indexOf(start, tagEnd.lastIndex);
  }
  return elements;
}

/** [text] without its comments; an unterminated comment is refused. One pass. */
function withoutComments(text) {
  let out = '';
  let at = 0;
  for (;;) {
    const open = text.indexOf('<!--', at);
    if (open < 0) return out + text.slice(at);
    const close = text.indexOf('-->', open + 4);
    if (close < 0) throw notWord();
    out += text.slice(at, open);
    at = close + 3;
  }
}

const XML_ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" };

function xmlAttributeValue(raw) {
  return raw.replace(/&(\w+);|&/g, (match, entity) => {
    if (!entity || !Object.hasOwn(XML_ENTITIES, entity)) throw notWord();
    return XML_ENTITIES[entity];
  });
}

/** A relationship target as a package part name (no encoding, dot segment or backslash). */
function packagePartName(target) {
  if (typeof target !== 'string') throw notWord();
  const name = target.startsWith('/') ? target.slice(1) : target;
  if (!/^[A-Za-z0-9_][A-Za-z0-9_./-]*$/.test(name) || name.split('/').some((s) => s === '' || s === '.' || s === '..')) {
    throw notWord();
  }
  return name;
}

async function proveDoc(read, size) {
  if (size < 1024) throw notWord();
  const header = await read(0, 512);
  if (header.length !== 512 || CFB_SIGNATURE.some((byte, i) => header[i] !== byte)) throw notWord();
  // Version 3 (512-byte sectors) or 4 (4096), little endian, 64-byte mini sectors.
  const major = le16(header, 26);
  const sectorShift = le16(header, 30);
  if (le16(header, 28) !== 0xfffe || le16(header, 32) !== 6 ||
      !((major === 3 && sectorShift === 9) || (major === 4 && sectorShift === 12))) {
    throw notWord();
  }
  const sectorSize = 1 << sectorShift;
  const perSector = sectorSize / 4;
  const fatSectors = le32(header, 44);
  const firstDirectory = le32(header, 48);
  const firstDifat = le32(header, 68);
  const difatSectors = Math.min(le32(header, 72), MAX_CFB_DIFAT_SECTORS);

  const sectors = new Map();
  const sector = async (id) => {
    if (id >= 0xfffffffa) throw notWord();
    if (!sectors.has(id)) {
      const start = (id + 1) * sectorSize;
      if (start >= size) throw notWord();
      const window = await read(start, sectorSize * CFB_PREFETCH_SECTORS);
      for (let i = 0; i * sectorSize < window.length; i++) {
        // The last sector may be short: its missing end reads as zeros.
        const bytes = new Uint8Array(sectorSize);
        bytes.set(window.subarray(i * sectorSize, (i + 1) * sectorSize));
        if (!sectors.has(id + i)) sectors.set(id + i, bytes);
      }
    }
    return sectors.get(id);
  };
  // The id of the index-th FAT sector: 109 are in the header, the rest in DIFAT sectors.
  const fatSectorId = async (index) => {
    if (index >= fatSectors) throw notWord();
    if (index < 109) return le32(header, 76 + index * 4);
    let rest = index - 109;
    let difat = firstDifat;
    for (let hop = 0; hop < difatSectors; hop++) {
      const bytes = await sector(difat);
      if (rest < perSector - 1) return le32(bytes, rest * 4);
      rest -= perSector - 1;
      difat = le32(bytes, sectorSize - 4);
    }
    throw notWord();
  };
  const nextSector = async (id) => {
    const fat = await sector(await fatSectorId(Math.floor(id / perSector)));
    return le32(fat, (id % perSector) * 4);
  };

  // The directory: the sectors of its chain, every entry of each.
  const entries = [];
  const seen = new Set();
  for (let id = firstDirectory; id !== CFB_END_OF_CHAIN; id = await nextSector(id)) {
    if (seen.has(id) || seen.size >= MAX_CFB_DIRECTORY_SECTORS) throw notWord();
    seen.add(id);
    const bytes = await sector(id);
    for (let at = 0; at < sectorSize; at += 128) {
      const nameLength = le16(bytes, at + 64);
      let name = '';
      if (nameLength >= 2 && nameLength <= 64 && nameLength % 2 === 0) {
        for (let c = 0; c < (nameLength - 2) / 2; c++) name += String.fromCharCode(le16(bytes, at + c * 2));
      }
      entries.push({
        name: name.toUpperCase(),
        type: bytes[at + 66],
        left: le32(bytes, at + 68),
        right: le32(bytes, at + 72),
        child: le32(bytes, at + 76),
      });
    }
  }
  if (entries.length === 0 || entries[0].type !== 5) throw notWord();

  // The root storage's own children: the tree under its `child`, by left and
  // right siblings only (an object embedded in a document is deeper, not here).
  const names = new Map();
  const visited = new Set();
  const pending = [entries[0].child];
  while (pending.length > 0) {
    const id = pending.pop();
    if (id === CFB_NO_STREAM) continue;
    if (id >= entries.length || visited.has(id)) throw notWord();
    visited.add(id);
    const entry = entries[id];
    if ((entry.type !== 1 && entry.type !== 2) || names.has(entry.name)) throw notWord();
    names.set(entry.name, entry);
    pending.push(entry.left, entry.right);
  }
  return names.get('WORDDOCUMENT')?.type === 2 &&
    !names.has('WORKBOOK') && !names.has('BOOK') && !names.has('POWERPOINT DOCUMENT');
}

/** Marks an unverifiable candidate failed and drops its bytes, unless a confirm just won. */
async function rejectInvalidPlanUpload(row, userId, env, reason, code) {
  const marked = await supabaseServiceFetch(
    env,
    'PATCH',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(row.id)}&owner_id=eq.${encodeURIComponent(userId)}` +
      `&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload`,
    { status: 'failed' },
    { preferRepresentation: true },
  );
  if (!marked.ok) throw new WorkerError('Failed to reject invalid plan upload', 502);
  if ((await marked.json()).length !== 1) {
    // A concurrent confirm or cancellation won the status CAS: never delete
    // bytes that may now be a live plan.
    throw new WorkerError('Plan media changed during verification', 409, 'invalid_state');
  }
  await bestEffortDeleteObject(row.object_key, env);
  throw new WorkerError(reason, 422, code);
}

async function handlePlanConfirm(request, env, plan) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const parentId = requireUuid(body[plan.idField], plan.idField);
  const mediaObjectId = requireUuid(body.mediaObjectId, 'mediaObjectId');
  const expectedMediaId = expectedPlanMediaId(body);

  const parent = await loadOwnedPlanParent(plan, parentId, userId, env);
  const row = await findPlanMedia(mediaObjectId, userId, env);
  if (!row) throw new WorkerError('Media not found', 404, 'media_not_found');
  const type = planMediaType(row.content_type);
  if (
    row.bucket !== env.R2_BUCKET_NAME ||
    !type ||
    row.media_type !== type.mediaType ||
    !isExpectedPlanObject(plan, row, userId, parentId)
  ) {
    throw new WorkerError(`Media does not belong to this ${plan.noun} plan`, 409, 'media_mismatch');
  }
  if (row.status === 'ready' && parent.plan_media_id === mediaObjectId) {
    // Ready is only ever set together with the switch, in one transaction, so
    // a retry after a lost response finds the work done.
    return corsResponse({ [plan.idField]: parentId, mediaObjectId, alreadyConfirmed: true }, 200, env);
  }
  if (parent.plan_media_id !== expectedMediaId) {
    throw new WorkerError(`${plan.title} plan changed`, 409, 'stale_replacement');
  }
  if (row.status === 'failed') throw new WorkerError('This upload was rejected', 409, 'upload_rejected');
  if (row.status === 'pending_delete' || row.status === 'deleted') {
    throw new WorkerError('This media was removed', 410, 'media_removed');
  }
  if (row.status !== 'pending_upload') {
    throw new WorkerError(`Unexpected media status: ${row.status}`, 409, 'invalid_state');
  }

  const object = await env.MEDIA_BUCKET.head(row.object_key);
  if (!object) throw new WorkerError('The upload has not arrived', 409, 'upload_incomplete');
  if (object.size > type.maxBytes) {
    return rejectInvalidPlanUpload(row, userId, env, 'R2 object size is invalid', planTooLargeCode(type));
  }
  if (object.size < 1) {
    return rejectInvalidPlanUpload(row, userId, env, 'R2 object size is invalid', 'unsupported_media_type');
  }
  const signature = await env.MEDIA_BUCKET.get(row.object_key, {
    range: { offset: 0, length: SIGNATURE_BYTES_TO_READ },
  });
  if (!signature) throw new WorkerError('The upload has not arrived', 409, 'upload_incomplete');
  const detected = detectPlanMimeFromBytes(new Uint8Array(await signature.arrayBuffer()));
  const observed = object.httpMetadata?.contentType ?? null;
  if (detected !== row.content_type || (observed !== null && observed !== row.content_type)) {
    return rejectInvalidPlanUpload(
      row,
      userId,
      env,
      'Uploaded type does not match authorized metadata',
      'media_type_mismatch',
    );
  }
  // A DOC or DOCX must be Word's own, not another Office file in the same
  // container (nothing is read for any other type).
  if (!(await proveWordDocument(env.MEDIA_BUCKET, row.object_key, object.size, detected))) {
    return rejectInvalidPlanUpload(
      row,
      userId,
      env,
      'Uploaded file is not a Word document',
      'media_type_mismatch',
    );
  }

  const res = await supabaseServiceFetch(
    env,
    'POST',
    plan.confirmRpc,
    {
      p_user_id: userId,
      [plan.rpcParentParam]: parentId,
      p_media_id: mediaObjectId,
      p_bucket: env.R2_BUCKET_NAME,
      p_expected_media_id: expectedMediaId,
      p_observed_size: object.size,
      p_observed_content_type: detected,
    },
    { preferRepresentation: true },
  );
  if (!res.ok) throw new WorkerError(`Failed to attach ${plan.noun} plan`, 502);
  const rows = await res.json();
  const result = Array.isArray(rows) ? rows[0] : rows;
  switch (result?.outcome) {
    case 'attached':
    case 'already_attached':
      break;
    case plan.notFoundCode:
      throw new WorkerError(`${plan.title} not found or not owned by user`, 404, plan.notFoundCode);
    case 'stale_replacement':
      throw new WorkerError(`${plan.title} plan changed`, 409, 'stale_replacement');
    case 'media_not_found':
      throw new WorkerError(`Media does not belong to this ${plan.noun} plan`, 409, 'media_mismatch');
    default:
      throw new WorkerError('Plan could not be attached', 409, 'invalid_state');
  }

  let cleanupPending = false;
  if (result.previous_media_id) {
    // The switch is committed; retiring the old object is finished here or,
    // failing that, by the pending-delete sweep. It never undoes the switch.
    const old = await findPlanMedia(result.previous_media_id, userId, env);
    cleanupPending = !old ||
      !isExpectedPlanObject(plan, old, userId, parentId) ||
      (await completePlanMediaRemoval(old, env)).cleanupPending === true;
  }
  return corsResponse(
    {
      [plan.idField]: parentId,
      mediaObjectId,
      previousMediaId: result.previous_media_id ?? null,
      ...(cleanupPending ? { cleanupPending: true } : {}),
    },
    200,
    env,
  );
}

/**
 * The current plan with a fresh short-lived signed read, or `plan: null`.
 * Nothing about a stored signed URL exists: each answer signs again.
 */
async function handlePlanGet(request, env, plan) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const parentId = requireUuid(new URL(request.url).searchParams.get(plan.idField), plan.idField);
  const parent = await loadOwnedPlanParent(plan, parentId, userId, env);
  if (!parent.plan_media_id) {
    return corsResponse({ [plan.idField]: parentId, plan: null }, 200, env, { 'Cache-Control': 'no-store' });
  }
  const row = await findPlanMedia(parent.plan_media_id, userId, env);
  const type = row ? planMediaType(row.content_type) : null;
  if (
    !row || !type || row.status !== 'ready' || row.bucket !== env.R2_BUCKET_NAME ||
    row.media_type !== type.mediaType || !isExpectedPlanObject(plan, row, userId, parentId)
  ) {
    throw new WorkerError(`${plan.title} plan is unavailable`, 409, 'invalid_state');
  }
  const url = await createPresignedR2Url({
    env,
    method: 'GET',
    objectKey: row.object_key,
    expiresInSeconds: GET_URL_TTL_SECONDS,
  });
  return corsResponse(
    {
      [plan.idField]: parentId,
      plan: {
        mediaObjectId: row.id,
        contentType: row.content_type,
        kind: type.kind,
        fileName: row.original_file_name ?? null,
        sizeBytes: Number(row.size_bytes) || null,
        url,
      },
      expiresInSeconds: GET_URL_TTL_SECONDS,
    },
    200,
    env,
    { 'Cache-Control': 'no-store' },
  );
}

/**
 * Cancels a candidate (`mediaObjectId` names a not-yet-attached upload of this
 * parent) or removes the current plan (RPC, guarded by `expectedMediaId`).
 * Idempotent; never touches another parent's or another kind's objects.
 */
async function handlePlanRemove(request, env, plan) {
  requireConfiguredBucket(env);
  const userId = await verifySupabaseTokenAndGetUserId(request, env);
  const body = await readJson(request);
  const parentId = requireUuid(body[plan.idField], plan.idField);
  const expectedMediaId = expectedPlanMediaId(body);
  const candidateId = body.mediaObjectId == null ? null : requireUuid(body.mediaObjectId, 'mediaObjectId');
  const parent = await loadOwnedPlanParent(plan, parentId, userId, env);
  await assertSubscriptionAllowsMediaChange(env, userId, subscriptionSectionOf(plan), parentId, candidateId);
  const ids = { [plan.idField]: parentId };

  if (candidateId) {
    const candidate = await findPlanMedia(candidateId, userId, env);
    if (
      candidate &&
      (candidate.bucket !== env.R2_BUCKET_NAME || !isExpectedPlanObject(plan, candidate, userId, parentId))
    ) {
      throw new WorkerError(`Media does not belong to this ${plan.noun} plan`, 409, 'media_mismatch');
    }
    if (!candidate || candidate.status === 'deleted') {
      return removalResponse(env, { ...ids, mediaObjectId: candidateId, alreadyRemoved: true });
    }
    if (candidate.status === 'pending_upload' || candidate.status === 'failed') {
      if (await markMediaPendingDelete(candidateId, candidate.status, env)) {
        const cleanup = await completePlanMediaRemoval({ ...candidate, status: 'pending_delete' }, env);
        return removalResponse(env, {
          ...ids,
          mediaObjectId: candidateId,
          ...(cleanup.cleanupPending ? { cleanupPending: true } : {}),
        });
      }
    } else if (candidate.status === 'pending_delete') {
      const cleanup = await completePlanMediaRemoval(candidate, env);
      return removalResponse(env, {
        ...ids,
        mediaObjectId: candidateId,
        alreadyRemoved: true,
        ...(cleanup.cleanupPending ? { cleanupPending: true } : {}),
      });
    }
    // A ready candidate is only ever the current plan; anything else changed
    // while this request ran.
    if (candidateId !== parent.plan_media_id) {
      throw new WorkerError(`${plan.title} plan changed`, 409, 'invalid_state');
    }
  }

  const res = await supabaseServiceFetch(
    env,
    'POST',
    plan.removeRpc,
    {
      p_user_id: userId,
      [plan.rpcParentParam]: parentId,
      p_bucket: env.R2_BUCKET_NAME,
      p_expected_media_id: expectedMediaId,
    },
    { preferRepresentation: true },
  );
  if (!res.ok) throw new WorkerError(`Failed to remove ${plan.noun} plan`, 502);
  const rows = await res.json();
  const result = Array.isArray(rows) ? rows[0] : rows;
  switch (result?.outcome) {
    case 'removed':
    case 'already_removed':
      break;
    case plan.notFoundCode:
      throw new WorkerError(`${plan.title} not found or not owned by user`, 404, plan.notFoundCode);
    case 'stale_replacement':
      throw new WorkerError(`${plan.title} plan changed`, 409, 'stale_replacement');
    default:
      throw new WorkerError('Plan could not be removed', 409, 'invalid_state');
  }
  let cleanupPending = false;
  if (result.previous_media_id) {
    const old = await findPlanMedia(result.previous_media_id, userId, env);
    cleanupPending = !old ||
      !isExpectedPlanObject(plan, old, userId, parentId) ||
      (await completePlanMediaRemoval(old, env)).cleanupPending === true;
  }
  return removalResponse(env, {
    ...ids,
    previousMediaId: result.previous_media_id ?? null,
    ...(cleanupPending ? { cleanupPending: true } : {}),
  });
}

/**
 * Finishes retiring a plan object already marked `pending_delete`: deletes its
 * R2 object and tombstones the row. A plan object still pointed at by its
 * parent is never deleted unless that parent is soft-deleted, in which case the
 * pointer is cleared first (only while the parent stays deleted and still
 * points at this exact object). Each step is idempotent; one that does not
 * finish leaves the row `pending_delete` for the sweep.
 */
async function completePlanMediaRemoval(row, env) {
  const identity = planKeyIdentity(row);
  if (!identity || row.bucket !== env.R2_BUCKET_NAME || row.status !== 'pending_delete') {
    return { cleanupPending: true };
  }
  const { plan, userId, parentId } = identity;
  try {
    const parentRes = await supabaseServiceFetch(
      env,
      'GET',
      `/rest/v1/${plan.table}?id=eq.${encodeURIComponent(parentId)}&select=id,owner_id,deleted_at,plan_media_id`,
    );
    if (!parentRes.ok) return { cleanupPending: true };
    const parent = (await parentRes.json())?.[0];
    if (parent && parent.owner_id !== userId) return { cleanupPending: true };
    if (parent?.plan_media_id === row.id) {
      if (!parent.deleted_at) return { cleanupPending: true };
      const cleared = await supabaseServiceFetch(
        env,
        'PATCH',
        `/rest/v1/${plan.table}?id=eq.${encodeURIComponent(parentId)}&owner_id=eq.${encodeURIComponent(userId)}` +
          `&plan_media_id=eq.${encodeURIComponent(row.id)}&deleted_at=not.is.null`,
        { plan_media_id: null },
        { preferRepresentation: true },
      );
      if (!cleared.ok || (await cleared.json()).length !== 1) return { cleanupPending: true };
    }
    if (!(await bestEffortDeleteObject(row.object_key, env))) return { cleanupPending: true };
    const tombstoned = await supabaseServiceFetch(
      env,
      'PATCH',
      `/rest/v1/media_objects?id=eq.${encodeURIComponent(row.id)}` +
        `&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_delete`,
      { status: 'deleted' },
    );
    return tombstoned.ok ? {} : { cleanupPending: true };
  } catch (_) {
    return { cleanupPending: true };
  }
}

function removalResponse(env, body) {
  return corsResponse({ removed: true, ...body }, 200, env, { 'Cache-Control': 'no-store' });
}

/**
 * Finishes removing a media object already marked `pending_delete`: unlinks
 * it from [parent]'s link table, deletes its R2 object and tombstones the row
 * as `deleted`. Each step is idempotent; one that does not complete leaves the
 * row in `pending_delete` — neither listed nor counted — for the sweep to
 * finish.
 */
async function completeMediaRemoval(parent, row, env) {
  const unlinked = await supabaseServiceFetch(
    env,
    'DELETE',
    `/rest/v1/${parent.linkTable}?media_id=eq.${encodeURIComponent(row.id)}`,
  );
  if (!unlinked.ok) return { cleanupPending: true };
  if (!(await bestEffortDeleteObject(row.object_key, env))) return { cleanupPending: true };
  const tombstoned = await supabaseServiceFetch(
    env,
    'PATCH',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(row.id)}&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_delete`,
    { status: 'deleted' },
  );
  return tombstoned.ok ? {} : { cleanupPending: true };
}

/**
 * Refuses unless [userId] owns the live (not soft-deleted) [parent] record
 * [parentId]. The 404 is only ever answered after the ownership query itself
 * succeeded, so the app may treat it as authoritative.
 */
function subscriptionSectionOf(parent) {
  return parent.idField === 'offerId' ? 'offers' : 'owners';
}

/**
 * Whether the account's plan lets this media change happen. Off unless the
 * deployment sets SUBSCRIPTION_ENFORCEMENT="on", which must ship together with
 * the subscription migration. When on, a backend that cannot answer refuses.
 */
export async function assertSubscriptionAllowsMediaChange(env, userId, section, itemId, mediaId) {
  if (env.SUBSCRIPTION_ENFORCEMENT !== 'on') return;
  const res = await supabaseServiceFetch(env, 'POST', '/rest/v1/rpc/subscription_authorize_media_change', {
    p_user: userId,
    p_section: section,
    p_item: itemId,
    p_media: mediaId ?? null,
  }, { preferRepresentation: true });
  if (!res.ok) throw new WorkerError('The plan could not be verified', 503, 'session_check_unavailable');
  const decision = await res.json();
  if (decision === 'allowed') return;
  if (decision === 'read_only') {
    throw new WorkerError('Adding and editing are paused on this plan', 403, 'subscription_read_only');
  }
  throw new WorkerError('This change is not covered by a saved edit', 403, 'subscription_edit_required');
}

async function assertOwnsParent(parent, parentId, userId, env) {
  const parentRes = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/${parent.table}?id=eq.${encodeURIComponent(parentId)}&owner_id=eq.${encodeURIComponent(userId)}&deleted_at=is.null&select=id`,
  );
  if (!parentRes.ok) throw new WorkerError(`Failed to verify ${parent.noun} ownership`, 502);
  const rows = await parentRes.json();
  if (!Array.isArray(rows) || rows.length === 0) {
    throw new WorkerError(`${parent.title} not found or not owned by user`, 404, parent.notFoundCode);
  }
}

/** The account's key prefix for one parent record's media. */
function parentKeyPrefix(parent, userId, parentId) {
  return `profiles/${userId}/${parent.keySegment}/${parentId}/`;
}

function parentObjectKey(parent, userId, parentId, mediaObjectId, contentType) {
  const extension = OFFER_MEDIA_TYPES[contentType]?.extension;
  // Deliberately nested under the existing profile-image account prefix —
  // see the file header comment for why.
  return `${parentKeyPrefix(parent, userId, parentId)}${mediaObjectId}.${extension}`;
}

function isExpectedParentObjectKey(parent, row, userId, parentId) {
  return (
    isAllowedOfferContentType(row.content_type) &&
    row.object_key === parentObjectKey(parent, userId, parentId, row.id, row.content_type)
  );
}

function isAllowedOfferContentType(contentType) {
  return typeof contentType === 'string' && Object.hasOwn(OFFER_MEDIA_TYPES, contentType);
}

/** Whether [contentType] may be newly uploaded as Offer media. */
function acceptsOfferUpload(contentType) {
  return isAllowedOfferContentType(contentType) && OFFER_MEDIA_TYPES[contentType].acceptsUploads === true;
}

/** A client-supplied UUID in canonical lower case; a 400 when malformed. */
function requireUuid(value, name) {
  if (typeof value !== 'string' || !MEDIA_ID_PATTERN.test(value)) {
    throw new WorkerError(`${name} is required`, 400, 'invalid_request');
  }
  return value.toLowerCase();
}

/** The media row with [mediaObjectId] under any owner, or null. */
async function findMediaById(mediaObjectId, env) {
  const res = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&select=id,owner_id,bucket,object_key,status,media_type,content_type,size_bytes`,
  );
  if (!res.ok) throw new WorkerError('Failed to load media object', 502);
  return (await res.json())?.[0] ?? null;
}

/** [userId]'s media row with [mediaObjectId], or null. */
async function findOwnedMedia(mediaObjectId, userId, env) {
  const res = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&owner_id=eq.${encodeURIComponent(userId)}&select=id,bucket,object_key,status,media_type,content_type`,
  );
  if (!res.ok) throw new WorkerError('Failed to load media object', 502);
  return (await res.json())?.[0] ?? null;
}

async function findParentMediaLink(parent, parentId, mediaObjectId, env) {
  const res = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/${parent.linkTable}?${parent.linkColumn}=eq.${encodeURIComponent(parentId)}&media_id=eq.${encodeURIComponent(mediaObjectId)}&select=media_id,ordinal`,
  );
  if (!res.ok) throw new WorkerError(`Failed to read ${parent.noun} media`, 502);
  return (await res.json())?.[0] ?? null;
}

/** Deletes a media row of this bucket only while it still has [status]. */
async function deleteMediaRowIfStatus(mediaObjectId, status, env) {
  const res = await supabaseServiceFetch(
    env,
    'DELETE',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.${encodeURIComponent(status)}`,
    undefined,
    { preferRepresentation: true },
  );
  if (!res.ok) throw new WorkerError('Failed to update media metadata', 502);
  const rows = await res.json();
  return Array.isArray(rows) && rows.length > 0;
}

/** Moves a media row of this bucket from [fromStatus] to `pending_delete`. */
async function markMediaPendingDelete(mediaObjectId, fromStatus, env) {
  const res = await supabaseServiceFetch(
    env,
    'PATCH',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.${encodeURIComponent(fromStatus)}`,
    { status: 'pending_delete', deleted_at: new Date().toISOString() },
    { preferRepresentation: true },
  );
  if (!res.ok) throw new WorkerError('Failed to update media metadata', 502);
  const rows = await res.json();
  return Array.isArray(rows) && rows.length > 0;
}

/** Deletes one R2 object; false when R2 refused. Never logs the key. */
async function bestEffortDeleteObject(objectKey, env) {
  try {
    await env.MEDIA_BUCKET.delete(objectKey);
    return true;
  } catch (_) {
    console.error('[r2-profile-upload] object deletion failed');
    return false;
  }
}

async function verifySupabaseTokenAndGetUserId(request, env) {
  if (!env.SUPABASE_URL || !env.SUPABASE_PUBLISHABLE_KEY) {
    throw new WorkerError('Missing Supabase public runtime configuration', 500);
  }
  const authorization = request.headers.get('Authorization') || '';
  if (!authorization.startsWith('Bearer ')) {
    throw new WorkerError('Missing or malformed Authorization header', 401);
  }
  const userRes = await fetch(`${env.SUPABASE_URL}/auth/v1/user`, {
    headers: { apikey: env.SUPABASE_PUBLISHABLE_KEY, Authorization: authorization },
  });
  if (!userRes.ok) throw new WorkerError('Invalid or expired Supabase access token', 401);
  const userId = (await userRes.json())?.id;
  if (!userId || typeof userId !== 'string') {
    throw new WorkerError('Supabase token validation returned no user id', 401);
  }
  let current;
  try {
    current = await isCurrentAppSession(authorization, env);
  } catch (error) {
    if (error instanceof ActiveSessionUnavailable) {
      throw new WorkerError('Session check unavailable', 503, 'session_check_unavailable');
    }
    throw error;
  }
  if (!current) {
    throw new WorkerError('Session superseded', 403, 'session_superseded');
  }
  return userId;
}

async function loadOwnedMedia(mediaObjectId, userId, env) {
  const mediaRes = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&owner_id=eq.${encodeURIComponent(userId)}&select=id,bucket,object_key,status,content_type,size_bytes`,
  );
  if (!mediaRes.ok) throw new WorkerError('Failed to load media object', 502);
  const row = (await mediaRes.json())?.[0];
  if (!row) throw new WorkerError('Media object not found or not owned by user', 404);
  return row;
}

async function loadProfileMediaId(userId, env) {
  const profileRes = await supabaseServiceFetch(
    env,
    'GET',
    `/rest/v1/profiles?id=eq.${encodeURIComponent(userId)}&select=profile_media_id`,
  );
  if (!profileRes.ok) throw new WorkerError('Failed to read profile media linkage', 502);
  return (await profileRes.json())?.[0]?.profile_media_id ?? null;
}

// [signedHeaders] (optional, lower-case names) are added to the signature: the caller of the
// URL must then send exactly those headers. Only the Toolkit PUT uses it.
async function createPresignedR2Url({ env, method, objectKey, contentType, expiresInSeconds, signedHeaders = {} }) {
  requireConfiguredBucket(env);
  if (!env.R2_S3_ENDPOINT || !env.R2_ACCESS_KEY_ID || !env.R2_SECRET_ACCESS_KEY) {
    throw new WorkerError('Missing R2 signing runtime configuration', 500);
  }
  const encodedKey = objectKey.split('/').map(encodeURIComponent).join('/');
  const signedUrl = new URL(`${env.R2_S3_ENDPOINT}/${env.R2_BUCKET_NAME}/${encodedKey}`);
  signedUrl.searchParams.set('X-Amz-Expires', String(expiresInSeconds));
  const headers = { ...(contentType ? { 'content-type': contentType } : {}), ...signedHeaders };
  const aws = new AwsClient({ accessKeyId: env.R2_ACCESS_KEY_ID, secretAccessKey: env.R2_SECRET_ACCESS_KEY });
  const signedRequest = await aws.sign(new Request(signedUrl, { method, headers }), {
    aws: { signQuery: true, service: 's3', region: 'auto' },
  });
  return signedRequest.url;
}

async function supabaseServiceFetch(env, method, path, body, options = {}) {
  if (!env.SUPABASE_SECRET_KEY) throw new WorkerError('Missing Supabase server secret', 500);
  const preferParts = [options.preferRepresentation ? 'return=representation' : 'return=minimal'];
  // ON CONFLICT DO NOTHING instead of PostgREST's default merge-duplicates,
  // matching the same client-side pattern already used for Favorites inserts
  // (see FavoriteService.addToFavorites) — makes a retried offer_media link
  // insert idempotent instead of erroring on the primary key.
  if (options.ignoreDuplicates) preferParts.push('resolution=ignore-duplicates');
  const headers = {
    apikey: env.SUPABASE_SECRET_KEY,
    'Content-Type': 'application/json',
    Prefer: preferParts.join(','),
  };
  return fetch(`${env.SUPABASE_URL}${path}`, {
    method,
    headers,
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
}

async function rejectInvalidUpload(row, userId, env, reason, status = 422, code = undefined) {
  await bestEffortDeleteInvalidObjectAndMarkFailed(row, userId, env);
  throw new WorkerError(reason, status, code);
}

async function bestEffortDeleteInvalidObjectAndMarkFailed(row, userId, env) {
  try {
    await env.MEDIA_BUCKET.delete(row.object_key);
  } catch (error) {
    console.error('[r2-profile-upload] invalid object deletion failed', error);
  }
  try {
    const marked = await supabaseServiceFetch(
      env,
      'PATCH',
      `/rest/v1/media_objects?id=eq.${encodeURIComponent(row.id)}&owner_id=eq.${encodeURIComponent(userId)}&status=eq.pending_upload`,
      { status: 'failed' },
    );
    // Not silently ignored. The row then stays pending_upload, which the
    // abandoned-upload cleanup removes once it is old enough.
    if (!marked.ok) console.error('[r2-profile-upload] failed-status update was refused', marked.status);
  } catch (error) {
    console.error('[r2-profile-upload] failed-status update failed', error);
  }
}

async function bestEffortDeletePendingMedia(mediaObjectId, userId, env) {
  try {
    await supabaseServiceFetch(
      env,
      'DELETE',
      `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&owner_id=eq.${encodeURIComponent(userId)}&status=eq.pending_upload`,
    );
  } catch (error) {
    console.error('[r2-profile-upload] pending metadata cleanup failed', error);
  }
}

async function bestEffortDeleteMediaById(mediaObjectId, userId, env) {
  try {
    const row = await loadOwnedMedia(mediaObjectId, userId, env);
    if (row.bucket !== env.R2_BUCKET_NAME || !isExpectedObjectKey(row, userId)) return;
    await env.MEDIA_BUCKET.delete(row.object_key);
    const deleted = await supabaseServiceFetch(
      env,
      'DELETE',
      `/rest/v1/media_objects?id=eq.${encodeURIComponent(mediaObjectId)}&owner_id=eq.${encodeURIComponent(userId)}`,
    );
    if (!deleted.ok) throw new Error('metadata deletion failed');
  } catch (error) {
    console.error('[r2-profile-upload] replaced media cleanup failed', error);
  }
}

/**
 * Withdraws abandoned uploads — `pending_upload` for longer than
 * PENDING_CLEANUP_AGE_MS — of ONE media entity, the one [scope] names: the
 * caller's profile image (profileCleanupScope), or one Offer's or one Owner's
 * media (parentCleanupScope). At most 10 per call, only the caller's rows,
 * only in this bucket. Best effort: never throws.
 *
 * Never account-wide: an authorize for one entity must not withdraw an upload
 * the app may still be retrying for another — a different Offer or Owner, or
 * the profile image — however old it is. The key filter is part of the query,
 * so another entity's older rows cannot fill the batch, and every row is
 * checked against the entity's exact key again before anything is deleted.
 */
async function bestEffortCleanupAbandonedPending(userId, env, scope) {
  try {
    const response = await supabaseServiceFetch(
      env,
      'GET',
      `/rest/v1/media_objects?owner_id=eq.${encodeURIComponent(userId)}&bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload${scope.keyFilter}&select=id,object_key,content_type,created_at&limit=10&order=created_at.asc`,
    );
    if (!response.ok) return;
    const cutoff = Date.now() - PENDING_CLEANUP_AGE_MS;
    for (const row of (await response.json()) ?? []) {
      if (!scope.includes(row)) continue;
      const createdAt = Date.parse(row.created_at);
      if (!Number.isNaN(createdAt) && createdAt <= cutoff) {
        try { await env.MEDIA_BUCKET.delete(row.object_key); } catch (_) { /* metadata cleanup still applies */ }
        await supabaseServiceFetch(
          env,
          'DELETE',
          `/rest/v1/media_objects?id=eq.${encodeURIComponent(row.id)}&owner_id=eq.${encodeURIComponent(userId)}&status=eq.pending_upload`,
        );
      }
    }
  } catch (error) {
    console.error('[r2-profile-upload] abandoned pending cleanup failed', error);
  }
}

/**
 * The caller's profile image: keys directly under the account prefix,
 * `profiles/<uid>/<mediaId>.<ext>` — never the Offer and Owner media nested
 * below it (`profiles/<uid>/<segment>/<id>/...`).
 */
function profileCleanupScope(userId) {
  const accountPrefix = `profiles/${userId}/`;
  return {
    keyFilter:
      `&object_key=like.${encodeURIComponent(accountPrefix)}*` +
      `&object_key=not.like.${encodeURIComponent(`${accountPrefix}*/*`)}`,
    includes: (row) => isExpectedObjectKey(row, userId),
  };
}

/** One Offer's or one Owner's media: keys under that record's own prefix. */
function parentCleanupScope(parent, userId, parentId) {
  return {
    keyFilter: `&object_key=like.${encodeURIComponent(parentKeyPrefix(parent, userId, parentId))}*`,
    includes: (row) => isExpectedParentObjectKey(parent, row, userId, parentId),
  };
}

/**
 * Scheduled cleanup of Offer media. Returns a count-only report, never throws,
 * and never logs ids, keys or URLs.
 *
 * The mode comes from OFFER_MEDIA_SWEEP_MODE: `off` — also any missing or
 * unknown value — does nothing at all; `dry_run` runs the same selections and
 * only counts them; `on` applies them. Every sweep is confined to this
 * Worker's bucket and to Offer media keys, handles a small batch per run, and
 * guards each write by the status it expects, so it can never undo a
 * concurrent confirm and repeating it is harmless.
 *
 *   abandonedUploads   pending_upload older than 24 h: the row, then its bytes
 *   deletedOfferMedia  ready media of an Offer soft-deleted more than 7 days
 *                      ago: marked pending_delete
 *   pendingDeletes     pending_delete: unlinked, bytes deleted, tombstoned
 *                      `deleted`
 *   failedUploads      failed older than 7 days: the row (its bytes were
 *                      deleted at rejection; deleted again, idempotently)
 */
export function runOfferMediaSweeps(env, options = {}) {
  return runMediaSweeps(MEDIA_PARENTS.offer, env, options);
}

/**
 * Scheduled cleanup of Owner media: the same four sweeps as
 * [runOfferMediaSweeps], confined to Owner media keys (`profiles/*\/owners/*`)
 * and to the `owner_media` / `owners` tables, with its own switch,
 * OWNER_MEDIA_SWEEP_MODE (missing or unknown is `off`). Its report names the
 * soft-deleted-parent sweep `deletedOwnerMedia`.
 */
export function runOwnerMediaSweeps(env, options = {}) {
  return runMediaSweeps(MEDIA_PARENTS.owner, env, options);
}

/** Separate, disabled-by-default Quotation cleanup. Never touches Offer,
 * Owner or Profile objects; only exact logo/PDF quotation keys qualify. */
export function runQuotationMediaSweeps(env, options = {}) {
  return runMediaSweeps(MEDIA_PARENTS.quotation, env, options);
}

/**
 * Scheduled cleanup of Offer land / plot plans. It follows the Offer media
 * rules and switch: `OFFER_MEDIA_SWEEP_MODE` (missing or unknown is `off`), the
 * same 24 h for abandoned uploads and 7 days for the plan of a soft-deleted
 * Offer and for failed uploads. Only exact `profiles/<uid>/offer-plans/<offer>/`
 * keys qualify, so it can never touch the gallery, an Owner plan, a profile
 * image or a Quotation file. The report names the soft-deleted-parent sweep
 * `deletedOfferPlans`.
 */
export function runOfferPlanSweeps(env, options = {}) {
  return runPlanSweeps(PLAN_PARENTS.offer, env, options);
}

/** [runOfferPlanSweeps] for Owner plans, under `OWNER_MEDIA_SWEEP_MODE`. */
export function runOwnerPlanSweeps(env, options = {}) {
  return runPlanSweeps(PLAN_PARENTS.owner, env, options);
}

async function runPlanSweeps(plan, env, { now = () => Date.now() } = {}) {
  const configured = env?.[plan.sweepModeVar];
  const mode = OFFER_MEDIA_SWEEP_MODES.has(configured) ? configured : 'off';
  const report = {
    mode,
    abandonedUploads: 0,
    [plan.deletedParentReportKey]: 0,
    pendingDeletes: 0,
    failedUploads: 0,
    errors: 0,
  };
  if (mode === 'off') return report;
  if (!env.R2_BUCKET_NAME || !env.MEDIA_BUCKET || !env.SUPABASE_URL || !env.SUPABASE_SECRET_KEY) {
    console.error(`[${plan.sweepLogTag}] missing configuration`);
    report.errors += 1;
    return report;
  }

  const context = {
    plan,
    env,
    at: now(),
    apply: mode === 'on',
    limit: mode === 'on' ? OFFER_MEDIA_SWEEP_BATCH : OFFER_MEDIA_SWEEP_DRY_RUN_LIMIT,
  };
  const sweeps = [
    ['abandonedUploads', sweepAbandonedPlanUploads],
    [plan.deletedParentReportKey, sweepDeletedParentPlans],
    ['pendingDeletes', sweepPendingPlanDeletes],
    ['failedUploads', sweepFailedPlanUploads],
  ];
  for (const [name, sweep] of sweeps) {
    try {
      const result = await sweep(context);
      report[name] = result.count;
      report.errors += result.errors;
    } catch (_) {
      report.errors += 1;
    }
  }
  console.log(
    `[${plan.sweepLogTag}] mode=${mode} abandonedUploads=${report.abandonedUploads} ` +
      `${plan.deletedParentReportKey}=${report[plan.deletedParentReportKey]} pendingDeletes=${report.pendingDeletes} ` +
      `failedUploads=${report.failedUploads} errors=${report.errors}`,
  );
  return report;
}

/** Marks [rows] `pending_delete` from [fromStatus] and finishes each one. */
async function retirePlanRows(rows, fromStatus, { env, apply }) {
  if (!apply) return { count: rows.length, errors: 0 };
  let count = 0;
  let errors = 0;
  for (const row of rows) {
    try {
      if (!(await markMediaPendingDelete(row.id, fromStatus, env))) continue;
      const result = await completePlanMediaRemoval(
        { ...row, bucket: env.R2_BUCKET_NAME, status: 'pending_delete' },
        env,
      );
      if (result.cleanupPending) errors += 1;
      else count += 1;
    } catch (_) {
      errors += 1;
    }
  }
  return { count, errors };
}

async function sweepAbandonedPlanUploads({ plan, env, at, apply, limit }) {
  const cutoff = new Date(at - PENDING_CLEANUP_AGE_MS).toISOString();
  const rows = await selectRows(
    env,
    `/rest/v1/media_objects?bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload` +
      `&created_at=lt.${encodeURIComponent(cutoff)}&object_key=like.${encodeURIComponent(plan.keyPattern)}` +
      `&select=id,object_key,content_type&order=created_at.asc&limit=${limit}`,
  );
  return retirePlanRows(rows.filter((row) => planKeyIdentity(row)?.plan === plan), 'pending_upload', { env, apply });
}

/**
 * The ready plan of a parent record soft-deleted more than the retention period
 * ago: marked `pending_delete`. The pending-delete sweep then clears the
 * parent's pointer (the parent stays deleted) and removes the object.
 */
async function sweepDeletedParentPlans({ plan, env, at, apply, limit }) {
  const cutoff = new Date(at - OFFER_MEDIA_RETENTION_MS).toISOString();
  const parents = await selectRows(
    env,
    `/rest/v1/${plan.table}?deleted_at=lt.${encodeURIComponent(cutoff)}&plan_media_id=not.is.null` +
      `&select=id,owner_id,plan_media_id&order=deleted_at.asc&limit=${limit}`,
  );
  const eligible = [];
  for (const parent of parents) {
    const media = await findMediaById(parent.plan_media_id, env);
    const identity = media ? planKeyIdentity(media) : null;
    if (
      media && media.status === 'ready' && media.bucket === env.R2_BUCKET_NAME && identity &&
      identity.plan === plan && identity.parentId === parent.id &&
      identity.userId === parent.owner_id && media.owner_id === parent.owner_id
    ) {
      eligible.push(media);
    }
  }
  if (!apply) return { count: eligible.length, errors: 0 };
  let count = 0;
  let errors = 0;
  for (const media of eligible) {
    try {
      // From here the plan is neither listed nor counted; the pending-delete
      // sweep owns finishing it, even if this run stops early.
      if (await markMediaPendingDelete(media.id, 'ready', env)) count += 1;
    } catch (_) {
      errors += 1;
    }
  }
  return { count, errors };
}

async function sweepPendingPlanDeletes({ plan, env, apply, limit }) {
  const rows = await selectRows(
    env,
    `/rest/v1/media_objects?bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_delete` +
      `&object_key=like.${encodeURIComponent(plan.keyPattern)}` +
      `&select=id,bucket,object_key,content_type,status&order=updated_at.asc&limit=${limit}`,
  );
  const eligible = rows.filter((row) => planKeyIdentity(row)?.plan === plan);
  if (!apply) return { count: eligible.length, errors: 0 };
  let count = 0;
  let errors = 0;
  for (const row of eligible) {
    try {
      const result = await completePlanMediaRemoval(row, env);
      if (result.cleanupPending) errors += 1;
      else count += 1;
    } catch (_) {
      errors += 1;
    }
  }
  return { count, errors };
}

async function sweepFailedPlanUploads({ plan, env, at, apply, limit }) {
  const cutoff = new Date(at - OFFER_MEDIA_RETENTION_MS).toISOString();
  const rows = await selectRows(
    env,
    `/rest/v1/media_objects?bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.failed` +
      `&updated_at=lt.${encodeURIComponent(cutoff)}&object_key=like.${encodeURIComponent(plan.keyPattern)}` +
      `&select=id,object_key,content_type&order=updated_at.asc&limit=${limit}`,
  );
  return retirePlanRows(rows.filter((row) => planKeyIdentity(row)?.plan === plan), 'failed', { env, apply });
}

async function runMediaSweeps(parent, env, { now = () => Date.now() } = {}) {
  const configured = env?.[parent.sweepModeVar];
  const mode = OFFER_MEDIA_SWEEP_MODES.has(configured) ? configured : 'off';
  const report = {
    mode,
    abandonedUploads: 0,
    [parent.deletedParentReportKey]: 0,
    pendingDeletes: 0,
    failedUploads: 0,
    errors: 0,
  };
  if (mode === 'off') return report;
  if (!env.R2_BUCKET_NAME || !env.MEDIA_BUCKET || !env.SUPABASE_URL || !env.SUPABASE_SECRET_KEY) {
    console.error(`[${parent.sweepLogTag}] missing configuration`);
    report.errors += 1;
    return report;
  }

  const context = {
    parent,
    env,
    at: now(),
    apply: mode === 'on',
    limit: mode === 'on' ? OFFER_MEDIA_SWEEP_BATCH : OFFER_MEDIA_SWEEP_DRY_RUN_LIMIT,
  };
  const sweeps = [
    ['abandonedUploads', sweepAbandonedUploads],
    [parent.deletedParentReportKey, sweepDeletedParentMedia],
    ['pendingDeletes', sweepPendingDeletes],
    ['failedUploads', sweepFailedUploads],
  ];
  for (const [name, sweep] of sweeps) {
    try {
      const result = await sweep(context);
      report[name] = result.count;
      report.errors += result.errors;
    } catch (_) {
      report.errors += 1;
    }
  }
  console.log(
    `[${parent.sweepLogTag}] mode=${mode} abandonedUploads=${report.abandonedUploads} ` +
      `${parent.deletedParentReportKey}=${report[parent.deletedParentReportKey]} pendingDeletes=${report.pendingDeletes} ` +
      `failedUploads=${report.failedUploads} errors=${report.errors}`,
  );
  return report;
}

async function sweepAbandonedUploads({ parent, env, at, apply, limit }) {
  const cutoff = new Date(at - PENDING_CLEANUP_AGE_MS).toISOString();
  const rows = await selectRows(
    env,
    `/rest/v1/media_objects?bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_upload` +
      `&created_at=lt.${encodeURIComponent(cutoff)}&object_key=like.${encodeURIComponent(parent.keyPattern)}` +
      `&select=id,object_key,content_type&order=created_at.asc&limit=${limit}`,
  );
  const eligible = parent === MEDIA_PARENTS.quotation
    ? rows.filter((row) => quotationKeyIdentity(row)) : rows;
  if (!apply) return { count: eligible.length, errors: 0 };
  let count = 0;
  let errors = 0;
  for (const row of eligible) {
    try {
      if (parent === MEDIA_PARENTS.quotation) {
        if (!(await markMediaPendingDelete(row.id, 'pending_upload', env))) continue;
        const result = await completeQuotationMediaRemoval({
          ...row, bucket: env.R2_BUCKET_NAME, status: 'pending_delete',
        }, env);
        if (result.cleanupPending) errors += 1;
        else count += 1;
        continue;
      }
      // Row first: once it is gone no confirm can attach it, so deleting the
      // bytes afterwards can never leave a ready item without its object.
      if (!(await deleteMediaRowIfStatus(row.id, 'pending_upload', env))) continue;
      if (await bestEffortDeleteObject(row.object_key, env)) count += 1;
      else errors += 1;
    } catch (_) {
      errors += 1;
    }
  }
  return { count, errors };
}

/**
 * Ready media of a parent record (Offer or Owner) soft-deleted more than the
 * retention period ago: marked `pending_delete`. Owner decision: the same 7
 * days for both.
 */
async function sweepDeletedParentMedia({ parent, env, at, apply, limit }) {
  const cutoff = new Date(at - OFFER_MEDIA_RETENTION_MS).toISOString();
  const quotationOnly = parent === MEDIA_PARENTS.quotation;
  const rows = await selectRows(
    env,
    `/rest/v1/${parent.linkTable}?select=media_id,${quotationOnly ? 'quotation_id,role,' : ''}` +
      `${parent.table}!inner(deleted_at${quotationOnly ? ',owner_id' : ''}),` +
      `media_objects!inner(id,bucket,status${quotationOnly ? ',object_key,content_type' : ''})` +
      `&${parent.table}.deleted_at=lt.${encodeURIComponent(cutoff)}` +
      `&media_objects.bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&media_objects.status=eq.ready` +
      (quotationOnly ? '&role=in.(logo,pdf)' : '') +
      `&limit=${limit}`,
  );
  const eligible = quotationOnly ? rows.filter((row) => {
    const identity = quotationKeyIdentity(row.media_objects);
    return identity && identity.quotationId === row.quotation_id &&
      identity.userId === row.quotations?.owner_id &&
      QUOTATION_ROLE_COLUMNS[identity.role].linkRole === row.role;
  }) : rows;
  if (!apply) return { count: eligible.length, errors: 0 };
  let count = 0;
  let errors = 0;
  for (const row of eligible) {
    try {
      // From here the item is neither listed nor counted; the pending-delete
      // sweep owns finishing it, even if this run stops early.
      if (await markMediaPendingDelete(row.media_id, 'ready', env)) count += 1;
    } catch (_) {
      errors += 1;
    }
  }
  return { count, errors };
}

async function sweepPendingDeletes({ parent, env, apply, limit }) {
  const rows = await selectRows(
    env,
    `/rest/v1/media_objects?bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.pending_delete` +
      `&object_key=like.${encodeURIComponent(parent.keyPattern)}` +
      `&select=id,bucket,object_key,content_type,status&order=updated_at.asc&limit=${limit}`,
  );
  const eligible = parent === MEDIA_PARENTS.quotation
    ? rows.filter((row) => quotationKeyIdentity(row)) : rows;
  if (!apply) return { count: eligible.length, errors: 0 };
  let count = 0;
  let errors = 0;
  for (const row of eligible) {
    try {
      const result = parent === MEDIA_PARENTS.quotation
        ? await completeQuotationMediaRemoval(row, env)
        : await completeMediaRemoval(parent, row, env);
      if (result.cleanupPending) errors += 1;
      else count += 1;
    } catch (_) {
      errors += 1;
    }
  }
  return { count, errors };
}

async function sweepFailedUploads({ parent, env, at, apply, limit }) {
  const cutoff = new Date(at - OFFER_MEDIA_RETENTION_MS).toISOString();
  const rows = await selectRows(
    env,
    `/rest/v1/media_objects?bucket=eq.${encodeURIComponent(env.R2_BUCKET_NAME)}&status=eq.failed` +
      `&updated_at=lt.${encodeURIComponent(cutoff)}&object_key=like.${encodeURIComponent(parent.keyPattern)}` +
      `&select=id,object_key,content_type&order=updated_at.asc&limit=${limit}`,
  );
  const eligible = parent === MEDIA_PARENTS.quotation
    ? rows.filter((row) => quotationKeyIdentity(row)) : rows;
  if (!apply) return { count: eligible.length, errors: 0 };
  let count = 0;
  let errors = 0;
  for (const row of eligible) {
    try {
      if (parent === MEDIA_PARENTS.quotation) {
        if (!(await markMediaPendingDelete(row.id, 'failed', env))) continue;
        const result = await completeQuotationMediaRemoval({
          ...row, bucket: env.R2_BUCKET_NAME, status: 'pending_delete',
        }, env);
        if (result.cleanupPending) errors += 1;
        else count += 1;
        continue;
      }
      if (!(await deleteMediaRowIfStatus(row.id, 'failed', env))) continue;
      await bestEffortDeleteObject(row.object_key, env);
      count += 1;
    } catch (_) {
      errors += 1;
    }
  }
  return { count, errors };
}

async function selectRows(env, path) {
  const res = await supabaseServiceFetch(env, 'GET', path);
  if (!res.ok) throw new WorkerError('Failed to read media metadata', 502);
  const rows = await res.json();
  return Array.isArray(rows) ? rows : [];
}

function requireConfiguredBucket(env) {
  if (!env.R2_BUCKET_NAME || !env.MEDIA_BUCKET) {
    throw new WorkerError('Missing configured R2 bucket', 500);
  }
}

function isAllowedContentType(contentType) {
  return ['image/jpeg', 'image/png', 'image/webp', 'image/heic'].includes(contentType);
}

function expectedObjectKey(userId, mediaObjectId, contentType) {
  const extension = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp', 'image/heic': 'heic' }[contentType];
  return `profiles/${userId}/${mediaObjectId}.${extension}`;
}

function isExpectedObjectKey(row, userId) {
  return isAllowedContentType(row.content_type) && row.object_key === expectedObjectKey(userId, row.id, row.content_type);
}

function sanitizeOriginalFileName(value) {
  if (typeof value !== 'string') return null;
  const name = value.replace(/[\\/]/g, '/').split('/').pop().replace(/[\u0000-\u001f\u007f]/g, '').trim();
  return name ? name.slice(0, 255) : null;
}

function detectImageMimeFromBytes(bytes) {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return 'image/jpeg';
  if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 && bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a) return 'image/png';
  if (bytes.length >= 12 && bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 && bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) return 'image/webp';
  if (bytes.length >= 12 && bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
    for (let offset = 8; offset + 3 < bytes.length; offset += 4) {
      const brand = String.fromCharCode(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3]).toLowerCase();
      if (['heic', 'heix', 'hevc', 'hevx'].includes(brand)) return 'image/heic';
    }
  }
  return null;
}

/**
 * Offer media only: the real container type of an uploaded file from its
 * leading bytes. Images use the same detector as profile images. Videos are
 * ISO base-media files whose `ftyp` box names a brand; the major brand is
 * authoritative, and compatible brands are consulted only when the major
 * brand is unknown and the file is not a HEIF image. Anything else is null.
 * This proves the container, not the codec inside it.
 */
function detectOfferMediaMimeFromBytes(bytes) {
  if (!isIsoBaseMedia(bytes)) return detectImageMimeFromBytes(bytes);

  const major = brandAt(bytes, 8);
  const byMajor = videoMimeForBrand(major);
  if (byMajor) return byMajor;

  const image = detectImageMimeFromBytes(bytes);
  if (image) return image;

  const boxSize = ((bytes[0] << 24) >>> 0) + (bytes[1] << 16) + (bytes[2] << 8) + bytes[3];
  const end = Math.min(bytes.length, boxSize >= 16 ? boxSize : bytes.length);
  for (let offset = 16; offset + 4 <= end; offset += 4) {
    const byCompatible = videoMimeForBrand(brandAt(bytes, offset));
    if (byCompatible) return byCompatible;
  }
  return null;
}

function isIsoBaseMedia(bytes) {
  return bytes.length >= 12 && bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70;
}

function brandAt(bytes, offset) {
  return String.fromCharCode(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3]);
}

function videoMimeForBrand(brand) {
  if (MP4_BRANDS.has(brand)) return 'video/mp4';
  if (QUICKTIME_BRANDS.has(brand)) return 'video/quicktime';
  if (THREE_GPP_BRANDS.has(brand)) return 'video/3gpp';
  return null;
}

async function readJson(request) {
  try {
    const body = await request.json();
    if (!body || typeof body !== 'object' || Array.isArray(body)) throw new Error('invalid body');
    return body;
  } catch (_) {
    throw new WorkerError('Request body must be a JSON object', 400);
  }
}

function corsResponse(body, status, env, extraHeaders = {}) {
  return new Response(body === null ? null : JSON.stringify(body), {
    status,
    headers: {
      'Access-Control-Allow-Origin': env.ALLOWED_ORIGIN || '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization',
      'Content-Type': 'application/json',
      ...extraHeaders,
    },
  });
}

class WorkerError extends Error {
  // [code] is an optional stable, machine-readable reason the client maps to
  // a localized message; [message] stays diagnostic English.
  constructor(message, status = 400, code = undefined) {
    super(message);
    this.status = status;
    this.code = code;
  }
}
