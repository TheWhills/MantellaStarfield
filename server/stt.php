<?php
/**
 * UnityServer - Speech-to-Text Endpoint
 *
 * Receives audio file uploads from Unity DLL and transcribes via a
 * configured STT provider (Whisper by default; ported from
 * stt-whisper.php in abeiro/HerikaServer, the confirmed-working
 * reference implementation - Dwemer Dynamics' first/original server,
 * never migrated into the org, per Rangroo). Response contract:
 * plain-text body (the transcribed string, or empty on failure), NOT
 * JSON - this matches HerikaServer's actual contract and is what the
 * C++ client's makeSTT() already expects to receive directly as the
 * response body.
 */
error_reporting(E_ALL);
$path = dirname(__FILE__) . DIRECTORY_SEPARATOR;
require($path . "lib/bootstrap.php");
header('Content-Type: text/plain');

if ($_SERVER['REQUEST_METHOD'] !== 'POST') {
    unityLogWarn('stt rejected request method', ['method' => $_SERVER['REQUEST_METHOD'] ?? 'unknown']);
    http_response_code(405);
    exit;
}
if (!isset($_FILES['file']) || empty($_FILES['file']['tmp_name'])) {
    unityLogWarn('stt rejected request: missing file payload');
    http_response_code(400);
    exit;
}

unityLogInfo('stt upload received', [
    'filename' => $_FILES['file']['name'] ?? '',
    'size' => intval($_FILES['file']['size'] ?? 0),
    'mime' => $_FILES['file']['type'] ?? '',
]);

// Copy out of PHP's temp upload location before dispatching - the tmp_name
// file is only guaranteed to exist for the duration of this request, and
// provider connectors may want to keep a cache copy (matches HerikaServer's
// own soundcache/ pattern).
$cacheDir = $path . "stt" . DIRECTORY_SEPARATOR . "cache" . DIRECTORY_SEPARATOR;
if (!is_dir($cacheDir)) {
    @mkdir($cacheDir, 0775, true);
}
$finalName = $cacheDir . "_stt_" . md5($_FILES["file"]["tmp_name"] . microtime()) . ".wav";
if (!@copy($_FILES["file"]["tmp_name"], $finalName)) {
    unityLogWarn('stt failed to copy uploaded file to cache', ['dest' => $finalName]);
    http_response_code(500);
    exit;
}

// Provider selection - single provider for now (Whisper, matching current
// production use), but dispatched the same shape as connector/ picks an
// LLM provider, so adding stt-<provider>.php files later is a drop-in,
// not a restructure.
$sttProvider = strtolower(trim(getSetting('STT_PROVIDER', 'whisper')));

$text = '';
if ($sttProvider === 'whisper') {
    require_once($path . "stt" . DIRECTORY_SEPARATOR . "stt-whisper.php");
    $text = stt($finalName);
} else {
    unityLogWarn('stt unknown provider configured, no transcription performed', ['provider' => $sttProvider]);
}

echo $text;
