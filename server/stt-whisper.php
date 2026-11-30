<?php
/**
 * Whisper STT connector - ported from abeiro/HerikaServer's
 * stt/stt-whisper.php (confirmed working reference implementation).
 * Same manual multipart body construction (no curl dependency), same
 * OpenAI transcriptions endpoint contract. API-key resolution uses
 * UNITYServer's own getApiBadgeByLabel('openai') - confirmed to be the
 * same DB-backed API Badge system HerikaServer has, just without a
 * dedicated class wrapper (data_functions.php has the bare functions
 * directly: getApiBadgeByLabel, getAllApiBadges, saveApiBadge, etc.).
 *
 * Returns the transcribed text as a plain string, or "" on any failure -
 * caller (stt.php) echoes this directly as the response body.
 */

function stt(string $filePath): string {
    if (!file_exists($filePath) || filesize($filePath) === 0) {
        unityLogWarn('stt-whisper: audio file missing or empty', ['path' => $filePath]);
        return '';
    }

    $translate = getSettingBool('STT_WHISPER_TRANSLATE', false);
    $url = $translate
        ? "https://api.openai.com/v1/audio/translations"
        : "https://api.openai.com/v1/audio/transcriptions";
    $lang = getSetting('STT_WHISPER_LANG', 'en');

    // Manual multipart/form-data body, same shape as the reference
    // implementation - avoids a curl dependency, matches what OpenAI's
    // audio endpoints expect.
    $boundary = '----UnityFormBoundary' . md5(mt_rand() . microtime());
    $contentType = 'multipart/form-data; boundary=' . $boundary;
    $fileContent = file_get_contents($filePath);
    $filename = basename($filePath);

    // Prompt biases Whisper's recognition toward names it would
    // otherwise mangle (character names, place names). HerikaServer
    // seeds this from recent chat keywords via lastKeyWords() - left as
    // a static placeholder here since we haven't confirmed an
    // equivalent recent-context helper exists in UNITYServer yet. Worth
    // revisiting: wiring in the roster's activated NPC names at minimum
    // would likely help recognition accuracy for exactly the names that
    // matter most.
    $promptText = getSetting('STT_WHISPER_PROMPT', '');

    $multipartBody = "--{$boundary}\r\n"
        . "Content-Disposition: form-data; name=\"file\"; filename=\"{$filename}\"\r\n"
        . "Content-Type: audio/wav\r\n"
        . "Content-Transfer-Encoding: binary\r\n\r\n"
        . $fileContent . "\r\n"
        . "--{$boundary}\r\n"
        . "Content-Disposition: form-data; name=\"model\"\r\n\r\n"
        . "whisper-1\r\n";

    if ($promptText !== '') {
        $multipartBody .= "--{$boundary}\r\n"
            . "Content-Disposition: form-data; name=\"prompt\"\r\n\r\n"
            . "{$promptText}\r\n";
    }

    if (!$translate) {
        $multipartBody .= "--{$boundary}\r\n"
            . "Content-Disposition: form-data; name=\"language\"\r\n\r\n"
            . "{$lang}\r\n";
    }

    $multipartBody .= "--{$boundary}--\r\n";

    // API key: explicit STT override first, then the OpenAI API badge
    // directly - mirrors HerikaServer's own resolution order exactly
    // (dedicated OpenAI badge first, general STT config second). This
    // deliberately does NOT fall back to the default LLM connector's key -
    // that connector could be any provider (OpenRouter, Groq, etc.), and a
    // non-OpenAI key will not authenticate against OpenAI's own Whisper
    // endpoint at all. The OpenAI badge is specifically the one the STT
    // Whisper connector needs, regardless of what chat is configured to use.
    $apiKey = trim(getSetting('STT_WHISPER_API_KEY', ''));
    if ($apiKey === '') {
        $badge = getApiBadgeByLabel('openai');
        if (is_array($badge) && !empty($badge['api_key'])) {
            $apiKey = trim($badge['api_key']);
        }
    }
    if ($apiKey === '') {
        unityLogWarn('stt-whisper: no API key available (checked STT_WHISPER_API_KEY setting and OpenAI API badge)');
        return '';
    }

    $timeoutSeconds = function_exists('getSettingInt') ? getSettingInt('HTTP_TIMEOUT', 60) : 60;

    $contextOptions = [
        'http' => [
            'method' => 'POST',
            'header' => "Authorization: Bearer {$apiKey}\r\n"
                . "Content-Type: {$contentType}\r\n"
                . "Content-Length: " . strlen($multipartBody) . "\r\n",
            'content' => $multipartBody,
            'timeout' => $timeoutSeconds,
            'ignore_errors' => true,
        ],
    ];

    $context = stream_context_create($contextOptions);
    $response = @file_get_contents($url, false, $context);

    // Clean up the cached copy regardless of outcome.
    @unlink($filePath);

    if ($response === false || !is_string($response) || trim($response) === '') {
        unityLogWarn('stt-whisper: empty or failed response from OpenAI');
        return '';
    }

    $parsed = json_decode($response);
    if ($parsed === null || isset($parsed->error)) {
        unityLogWarn('stt-whisper: OpenAI returned an error', [
            'response_preview' => substr($response, 0, 200),
        ]);
        return '';
    }

    return isset($parsed->text) ? trim(strval($parsed->text)) : '';
}
