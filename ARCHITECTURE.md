1. Retry & Idempotency
•
Client-Generated Idempotency Key: When a technician submits an audit in  AuditProvider.submitAudit, the app generates a client-side UUID v4 (_uuid.v4()) once before any network attempt and persists it as the primary key (id) in the SQLite  AuditOutbox table with status PENDING.
•
Outbox State Machine & Single-Flight Guard:  OutboxSyncManager.flushOutbox guards concurrent flushes (e.g., connectivity_plus events overlapping with a manual sync tap) via an _isSyncing mutex and transitions each queued record PENDING → UPLOADING before calling the API.
•
Handling Mid-Response Drops: If connectivity drops after the backend commits the audit but before the HTTP 200/201 response reaches the device, Dio times out (receiveTimeout: 10s in  ApiClient) or throws a socket error, transitioning the outbox row from UPLOADING → FAILED.
•
Deterministic Retry Deduplication:  AppDatabase.getPendingAudits selects rows in PENDING or FAILED ordered by createdAt. On the next connectivity restoration or manual sync, the exact same outbox row is retried and transmits the identical auditId (audit.id) in  ApiClient.uploadAudit. The backend uses auditId as an idempotency key (upserting/deduplicating on conflict and returning 200/201), allowing the client to safely mark the row SYNCED without creating duplicate audit records.
2. Media & Storage Lifecycle
•
Photo Compression:  AuditProvider.pickPhoto performs two-stage client-side reduction:
i.
ImagePicker.pickImage captures/reads the image at imageQuality: 80.
ii.
Using the image package, the image is decoded, downscaled to fit within a 1024×1024 bounding box preserving aspect ratio (img.copyResize(..., width: 1024, height: 1024, maintainAspect: true)), and re-encoded as JPEG at quality: 75 (img.encodeJpg). The output is saved as compressed_<timestamp>.jpg inside getTemporaryDirectory(), and its path is stored in AuditOutbox.photoPath.
•
Upload Encoding (multipart/form-data vs. Base64):  ApiClient.uploadAudit uses multipart/form-data (FormData + MultipartFile.fromFile) rather than Base64-in-JSON. Streaming binary multipart avoids Base64's ~33% wire-size inflation and eliminates large Dart heap allocations from JSON-encoding megabytes of image strings over weak field networks. Before attaching, await file.exists() verifies the local file is still present so missing media never blocks the audit metadata payload.
•
Local File Cleanup After Sync: In the current MVP, compressed photos are written to the OS cache directory (getTemporaryDirectory()) rather than persistent app documents storage, and  OutboxSyncManager.flushOutbox transitions the SQLite record to SYNCED without explicitly unlinking photoPath on disk—relying on the OS to reclaim temporary directory files (while  AppDatabase.clearAllData wipes SQLite rows on logout). Moving unsynced photos to ApplicationSupportDirectory (so the OS cannot evict queued offline photos before sync) followed by an explicit File(photoPath).delete() upon SYNCED is a primary post-MVP lifecycle upgrade.
3. Production Scaling Trade-offs (3-Day MVP → 10,000 Field Technicians)
1.
Background Sync Reliability & Thundering-Herd Backoff:
◦
MVP Shortcut:  OutboxSyncManager only runs while the Flutter isolate is alive (connectivity_plus), retries every FAILED item immediately without retry caps or backoff, and does not recover rows left in UPLOADING if the OS kills the app mid-request.
◦
10k Redesign: Delegate queue flushing to native background schedulers (WorkManager on Android / BGTaskScheduler on iOS), add exponential backoff with random jitter (preventing 10,000 devices regaining signal at shift change from DDoSing the ingestion API), reset stale UPLOADING rows on startup, and separate transient 5xx/timeout failures from permanent 4xx validation errors (dead-letter queue with user-visible resolution).
2.
Decoupled Object Storage Uploads & Off-Main-Thread Compression:
◦
MVP Shortcut:  AuditProvider.pickPhoto runs pure-Dart img.decodeImage/copyResize on the main UI isolate (causing frame drops on budget field phones), stores pending files in OS-evictable TemporaryDirectory, and streams photos directly through the core /audits API server.
◦
10k Redesign: Use native hardware codecs off the UI thread (flutter_image_compress or Isolate.run), persist pending media in ApplicationSupportDirectory with deterministic cleanup + disk quota pruning post-sync, and upload photos directly to S3/GCS via pre-signed URLs (with resumable/chunked uploads) so the application tier only processes lightweight JSON audit metadata.
3.
Server-Watermark Paginated Delta Sync & Indexed Local Search:
◦
MVP Shortcut:  AssetProvider.refreshAssetsDeltaSync pulls /assets?updatedSince=... in a single unpaginated response, computes maxUpdatedAt by loading all rows into Dart memory, and mutates Asset.updatedAt = DateTime.now() locally on audit submission ( AuditProvider.submitAudit)—meaning a skewed client clock can advance maxUpdatedAt into the future and cause missed server deltas. Additionally,  AppDatabase.searchAssetsStream runs unindexed %query% LIKE full-table scans.
◦
10k Redesign: Replace client-clock timestamps with opaque server sync cursors/watermarks, paginate delta sync by technician region/site assignment, add SQLite indexes on (status, updatedAt) plus SQLite FTS5 for instant tag/name search across hundreds of thousands of assets, and paginate UI streams.
4.
Auth Token Refresh, Security Hardening & Observability:
◦
MVP Shortcut:  ApiClient uses a hardcoded cleartext LAN URL, includes a local mock-JWT fallback when unreachable, passes an unawaited authService.getToken() future in FormData's 'jwt' field ( api_client.dart), swallows DioException details in uploadAudit, wipes unsynced outbox data on logout ( AuthProvider.logout), and lacks 401 token refresh rotation despite storing refreshToken.
◦
10k Redesign: Enforce HTTPS/TLS with environment-flavored configs, remove the offline login bypass, implement a QueuedInterceptorsWrapper to silently rotate refreshToken on 401 (critical when technicians come back online days later with expired access tokens), block or warn on logout when unsynced outbox items exist, encrypt SQLite at rest with SQLCipher, and add Crashlytics + structured sync-queue telemetry.
