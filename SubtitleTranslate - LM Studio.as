/*
	Real time subtitle translate for PotPlayer using LM Studio / OpenAI-compatible API
*/

// void OnInitialize()
// void OnFinalize()
// string GetTitle() 														-> get title for UI
// string GetVersion														-> get version for manage
// string GetDesc()															-> get detail information
// string GetLoginTitle()													-> get title for login dialog
// string GetLoginDesc()													-> get desc for login dialog
// string GetUserText()														-> get user text for login dialog
// string GetPasswordText()													-> get password text for login dialog
// string ServerLogin(string User, string Pass)								-> login
// void ServerLogout()														-> logout
//------------------------------------------------------------------------------------------------
// array<string> GetSrcLangs() 												-> get source language
// array<string> GetDstLangs() 												-> get target language
// string Translate(string Text, string &in SrcLang, string &in DstLang) 	-> do translate !!

array<string> LangTable = 
{
	"",
	"Albanian",
	"Arabic",
	"Armenian",
	"Awadhi",
	"Azerbaijani",
	"Bashkir",
	"Basque",
	"Belarusian",
	"Bengali",
	"Bhojpuri",
	"Bosnian",
	"Brazilian Portuguese",
	"Bulgarian",
	"Cantonese",
	"Catalan",
	"Chhattisgarhi",
	"Chinese",
	"Croatian",
	"Czech",
	"Danish",
	"Dogri",
	"Dutch",
	"English",
	"Estonian",
	"Faroese",
	"Finnish",
	"French",
	"Galician",
	"Georgian",
	"German",
	"Greek",
	"Gujarati",
	"Haryanvi",
	"Hebrew",
	"Hindi",
	"Hungarian",
	"Indonesian",
	"Irish",
	"Italian",
	"Japanese",
	"Javanese",
	"Kannada",
	"Kashmiri",
	"Kazakh",
	"Konkani",
	"Korean",
	"Kyrgyz",
	"Latvian",
	"Lithuanian",
	"Macedonian",
	"Maithili",
	"Malay",
	"Maltese",
	"Mandarin",
	"Mandarin Chinese",
	"Marathi",
	"Marwari",
	"Min Nan",
	"Moldovan",
	"Mongolian",
	"Montenegrin",
	"Nepali",
	"Norwegian",
	"Oriya",
	"Pashto",
	"Persian",
	"Polish",
	"Portuguese",
	"Punjabi",
	"Rajasthani",
	"Romanian",
	"Russian",
	"Sanskrit",
	"Santali",
	"Serbian",
	"Sindhi",
	"Sinhala",
	"Slovak",
	"Slovene",
	"Slovenian",
	"Spanish",
	"Swedish",
	"Turkish",
	"Ukrainian",
	"Urdu",
	"Uzbek",
	"Vietnamese",
	"Welsh"
};

string UserAgent = "Mozilla/5.0 (Windows NT 6.1) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/41.0.2228.0 Safari/537.36";

// User-editable defaults.
// The login dialog can override DefaultBaseUrl, DefaultModel, and ApiKey at runtime.
string DefaultBaseUrl = "http://localhost:1234";
string DefaultModel = "";
string RequestTemperature = "0.2";
string RequestMaxTokens = "4096";
string RequestTopP = "0.9";
string RequestFrequencyPenalty = "0";
string RequestPresencePenalty = "0";
bool EnableRequestTimeout = true;
int RequestTimeoutMs = 30000;
bool DebugMode = false;
bool ProtectSubtitleMarkup = true;
bool EnableQualityRetry = true;
int MaxQualityRetries = 1;
bool EnableSubtitleCache = true;
int MaxCacheItems = 256;

array<string> ProtectionTokens =
{
	"__POT_TAG_A__",
	"__POT_TAG_B__",
	"__POT_TAG_C__",
	"__POT_TAG_D__",
	"__POT_TAG_E__",
	"__POT_TAG_F__",
	"__POT_TAG_G__",
	"__POT_TAG_H__",
	"__POT_TAG_I__",
	"__POT_TAG_J__",
	"__POT_TAG_K__",
	"__POT_TAG_L__",
	"__POT_TAG_M__",
	"__POT_TAG_N__",
	"__POT_TAG_O__",
	"__POT_TAG_P__",
	"__POT_TAG_Q__",
	"__POT_TAG_R__",
	"__POT_TAG_S__",
	"__POT_TAG_T__",
	"__POT_TAG_U__",
	"__POT_TAG_V__",
	"__POT_TAG_W__",
	"__POT_TAG_X__",
	"__POT_TAG_Y__",
	"__POT_TAG_Z__",
	"__POT_TAG_AA__",
	"__POT_TAG_AB__",
	"__POT_TAG_AC__",
	"__POT_TAG_AD__",
	"__POT_TAG_AE__",
	"__POT_TAG_AF__",
	"__POT_TAG_AG__",
	"__POT_TAG_AH__",
	"__POT_TAG_AI__",
	"__POT_TAG_AJ__",
	"__POT_TAG_AK__",
	"__POT_TAG_AL__",
	"__POT_TAG_AM__",
	"__POT_TAG_AN__",
	"__POT_TAG_AO__",
	"__POT_TAG_AP__",
	"__POT_TAG_AQ__",
	"__POT_TAG_AR__",
	"__POT_TAG_AS__",
	"__POT_TAG_AT__",
	"__POT_TAG_AU__",
	"__POT_TAG_AV__",
	"__POT_TAG_AW__",
	"__POT_TAG_AX__",
	"__POT_TAG_AY__",
	"__POT_TAG_AZ__",
	"__POT_TAG_BA__",
	"__POT_TAG_BB__",
	"__POT_TAG_BC__",
	"__POT_TAG_BD__",
	"__POT_TAG_BE__",
	"__POT_TAG_BF__",
	"__POT_TAG_BG__",
	"__POT_TAG_BH__",
	"__POT_TAG_BI__",
	"__POT_TAG_BJ__",
	"__POT_TAG_BK__",
	"__POT_TAG_BL__",
	"__POT_TAG_BM__",
	"__POT_TAG_BN__",
	"__POT_TAG_BO__",
	"__POT_TAG_BP__",
	"__POT_TAG_BQ__",
	"__POT_TAG_BR__",
	"__POT_TAG_BS__",
	"__POT_TAG_BT__",
	"__POT_TAG_BU__",
	"__POT_TAG_BV__",
	"__POT_TAG_BW__",
	"__POT_TAG_BX__",
	"__POT_TAG_BY__",
	"__POT_TAG_BZ__",
	"__POT_TAG_CA__",
	"__POT_TAG_CB__",
	"__POT_TAG_CC__",
	"__POT_TAG_CD__",
	"__POT_TAG_CE__",
	"__POT_TAG_CF__",
	"__POT_TAG_CG__",
	"__POT_TAG_CH__",
	"__POT_TAG_CI__",
	"__POT_TAG_CJ__",
	"__POT_TAG_CK__",
	"__POT_TAG_CL__",
	"__POT_TAG_CM__",
	"__POT_TAG_CN__",
	"__POT_TAG_CO__",
	"__POT_TAG_CP__",
	"__POT_TAG_CQ__",
	"__POT_TAG_CR__",
	"__POT_TAG_CS__",
	"__POT_TAG_CT__",
	"__POT_TAG_CU__",
	"__POT_TAG_CV__",
	"__POT_TAG_CW__",
	"__POT_TAG_CX__",
	"__POT_TAG_CY__",
	"__POT_TAG_CZ__",
	"__POT_TAG_DA__",
	"__POT_TAG_DB__",
	"__POT_TAG_DC__",
	"__POT_TAG_DD__",
	"__POT_TAG_DE__",
	"__POT_TAG_DF__",
	"__POT_TAG_DG__",
	"__POT_TAG_DH__",
	"__POT_TAG_DI__",
	"__POT_TAG_DJ__",
	"__POT_TAG_DK__",
	"__POT_TAG_DL__",
	"__POT_TAG_DM__",
	"__POT_TAG_DN__",
	"__POT_TAG_DO__",
	"__POT_TAG_DP__",
	"__POT_TAG_DQ__",
	"__POT_TAG_DR__",
	"__POT_TAG_DS__",
	"__POT_TAG_DT__",
	"__POT_TAG_DU__",
	"__POT_TAG_DV__",
	"__POT_TAG_DW__",
	"__POT_TAG_DX__"
};

string GetTitle()
{
	return "{$CP949=LM Studio 번역$}{$CP950=LM Studio 翻譯$}{$CP0=LM Studio translate$}";
}

string GetVersion()
{
	return "2";
}

string GetDesc()
{
	return "https://lmstudio.ai/";
}

string GetLoginTitle()
{
	return "LM Studio server";
}

string GetLoginDesc()
{
	return "Input OpenAI-compatible server URL. Optional password field: model=name;key=api-key";
}

string GetUserText()
{
	return "http url:";
}

string GetPasswordText()
{
	return "options:";
}

string http_url;
bool http_url_normalized = false;
string runtime_model;
string api_key;
string last_error;
array<string> CacheKeys;
array<string> CacheValues;

string ToAsciiLower(string text)
{
	int len = text.length();
	if (len == 0) return "";
	string upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ";
	string lower = "abcdefghijklmnopqrstuvwxyz";
	string ret = "";
	for (int i = 0; i < len; i++)
	{
		string ch = text.substr(i, 1);
		int idx = upper.find(ch);
		if (idx >= 0) ret += lower.substr(idx, 1);
		else ret += ch;
	}
	return ret;
}

string TrimWhitespace(string text)
{
	int len = text.length();
	int start = 0;
	while (start < len)
	{
		string ch = text.substr(start, 1);
		if (ch != " " && ch != "\t" && ch != "\r" && ch != "\n") break;
		start++;
	}
	int end = len;
	while (end > start)
	{
		string ch = text.substr(end - 1, 1);
		if (ch != " " && ch != "\t" && ch != "\r" && ch != "\n") break;
		end--;
	}
	if (start == 0 && end == len) return text;
	if (start >= end) return "";
	return text.substr(start, end - start);
}

bool HasOption(string options, string name)
{
	string target = name;
	target = TrimWhitespace(target);
	target = ToAsciiLower(target);
	if (target.empty()) return false;

	int pos = 0;
	int len = options.length();
	while (pos < len)
	{
		int end = options.find(";", pos);
		if (end < 0) end = len;

		string part = options.substr(pos, end - pos);
		int eq = part.find("=");
		if (eq > 0)
		{
			string key = part.substr(0, eq);
			key = TrimWhitespace(key);
			key = ToAsciiLower(key);
			if (key == target) return true;
		}

		pos = end + 1;
	}

	return false;
}

string GetOptionValue(string options, string name)
{
	string target = name;
	target = TrimWhitespace(target);
	target = ToAsciiLower(target);
	if (target.empty()) return "";

	string foundValue = "";
	int pos = 0;
	int len = options.length();
	while (pos < len)
	{
		int end = options.find(";", pos);
		if (end < 0) end = len;

		string part = options.substr(pos, end - pos);
		int eq = part.find("=");
		if (eq > 0)
		{
			string key = part.substr(0, eq);
			key = TrimWhitespace(key);
			key = ToAsciiLower(key);
			if (key == target)
			{
				string value = (eq + 1 < part.length()) ? part.substr(eq + 1) : "";
				value = TrimWhitespace(value);
				foundValue = value;
			}
		}

		pos = end + 1;
	}

	return foundValue;
}

void ClearCache()
{
	while (CacheKeys.size() > 0) CacheKeys.removeAt(CacheKeys.size() - 1);
	while (CacheValues.size() > 0) CacheValues.removeAt(CacheValues.size() - 1);
}

bool IsControlChar(string ch)
{
	if (ch.length() != 1) return false;
	string nul = "\x00";
	if (nul.length() == 1 && ch == nul) return true;
	string controls = "\x01\x02\x03\x04\x05\x06\x07\x08\t\n\x0B\x0C\r\x0E\x0F\x10\x11\x12\x13\x14\x15\x16\x17\x18\x19\x1A\x1B\x1C\x1D\x1E\x1F\x7F";
	return controls.find(ch) >= 0;
}

bool ContainsControlChar(string text)
{
	for (int i = 0, len = text.length(); i < len; i++)
	{
		if (IsControlChar(text.substr(i, 1))) return true;
	}
	return false;
}

bool ContainsControlOrWhitespace(string text)
{
	for (int i = 0, len = text.length(); i < len; i++)
	{
		string ch = text.substr(i, 1);
		if (ch == " " || IsControlChar(ch)) return true;
	}
	return false;
}

string StripControlChars(string text)
{
	string ret = "";
	for (int i = 0, len = text.length(); i < len; i++)
	{
		string ch = text.substr(i, 1);
		if (!IsControlChar(ch)) ret += ch;
	}
	return ret;
}

int DigitValue(string ch)
{
	if (ch.length() != 1) return -1;
	string digits = "0123456789";
	return digits.find(ch);
}

bool IsAsciiAlphaNum(string ch)
{
	if (ch.length() != 1) return false;
	string chars = "abcdefghijklmnopqrstuvwxyz0123456789";
	return chars.find(ch) >= 0;
}

bool IsHexDigit(string ch)
{
	if (ch.length() != 1) return false;
	string chars = "0123456789abcdefABCDEF";
	return chars.find(ch) >= 0;
}

int HexDigitValue(string ch)
{
	if (ch.length() != 1) return -1;
	int d = DigitValue(ch);
	if (d >= 0) return d;
	string lo = "abcdef";
	int idx = lo.find(ch);
	if (idx >= 0) return 10 + idx;
	string hi = "ABCDEF";
	idx = hi.find(ch);
	if (idx >= 0) return 10 + idx;
	return -1;
}

bool TryParseStrictPositiveInt(string text, int &out value)
{
	value = 0;
	int len = text.length();
	if (len == 0 || len > 9) return false;

	int firstDigit = DigitValue(text.substr(0, 1));
	if (firstDigit <= 0) return false;

	int num = firstDigit;
	for (int i = 1; i < len; i++)
	{
		int d = DigitValue(text.substr(i, 1));
		if (d < 0) return false;
		num = num * 10 + d;
	}

	value = num;
	return true;
}

bool TryParseStrictJsonNumber(string text, double &out value)
{
	value = 0.0;
	int len = text.length();
	if (len == 0 || len > 16) return false;

	int pos = 0;
	bool negative = false;
	if (text.substr(0, 1) == "-")
	{
		negative = true;
		pos = 1;
		if (pos >= len) return false;
	}

	int firstDigit = DigitValue(text.substr(pos, 1));
	if (firstDigit < 0) return false;

	double num = 0.0;
	if (firstDigit == 0)
	{
		pos++;
		if (pos < len && text.substr(pos, 1) != ".") return false;
	}
	else
	{
		while (pos < len)
		{
			int d = DigitValue(text.substr(pos, 1));
			if (d < 0) break;
			num = num * 10.0 + d;
			pos++;
		}
	}

	if (pos < len)
	{
		if (text.substr(pos, 1) != ".") return false;
		pos++;
		if (pos >= len) return false;

		double scale = 0.1;
		int fracDigits = 0;
		while (pos < len)
		{
			int d = DigitValue(text.substr(pos, 1));
			if (d < 0) return false;
			num += d * scale;
			scale *= 0.1;
			fracDigits++;
			pos++;
		}
		if (fracDigits == 0) return false;
	}

	if (pos != len) return false;
	value = negative ? -num : num;
	return true;
}

string SanitizeJsonNumber(string raw, string fallback, double minVal, double maxVal, bool exclusiveMin = false)
{
	string s = raw;
	s = TrimWhitespace(s);
	if (s.empty()) return fallback;
	if (minVal >= 0.0 && s.substr(0, 1) == "-") return fallback;

	double val = 0.0;
	if (!TryParseStrictJsonNumber(s, val)) return fallback;
	if ((exclusiveMin ? (val <= minVal) : (val < minVal)) || val > maxVal) return fallback;
	if (val == 0.0) return "0";
	return s;
}

string SanitizeJsonPositiveInt(string raw, string fallback, int minVal, int maxVal)
{
	string s = raw;
	s = TrimWhitespace(s);
	int val = 0;
	if (!TryParseStrictPositiveInt(s, val)) return fallback;
	if (val < minVal || val > maxVal) return fallback;
	return s;
}

string AppendOptionalJsonNumber(string key, string raw, string fallback, double minVal, double maxVal, bool exclusiveMin = false)
{
	string s = raw;
	s = TrimWhitespace(s);
	if (s.empty()) return "";
	return "\"" + key + "\": " + SanitizeJsonNumber(s, fallback, minVal, maxVal, exclusiveMin) + ",";
}

string AppendOptionalJsonPositiveInt(string key, string raw, string fallback, int minVal, int maxVal)
{
	string s = raw;
	s = TrimWhitespace(s);
	if (s.empty()) return "";
	return "\"" + key + "\": " + SanitizeJsonPositiveInt(s, fallback, minVal, maxVal) + ",";
}

int GetEffectiveRequestTimeoutMs()
{
	if (RequestTimeoutMs <= 0) return 30000;
	if (RequestTimeoutMs < 1000) return 1000;
	if (RequestTimeoutMs > 300000) return 300000;
	return RequestTimeoutMs;
}

int GetEffectiveMaxQualityRetries()
{
	if (MaxQualityRetries <= 0) return 0;
	if (MaxQualityRetries > 5) return 5;
	return MaxQualityRetries;
}

int GetEffectiveMaxCacheItems()
{
	if (MaxCacheItems <= 0) return 0;
	if (MaxCacheItems > 4096) return 4096;
	return MaxCacheItems;
}

bool IsValidHostname(string hostLower)
{
	int len = hostLower.length();
	if (len == 0 || len > 253) return false;

	int labelLen = 0;
	string prevChar = "";
	for (int i = 0; i < len; i++)
	{
		string ch = hostLower.substr(i, 1);
		if (ch == ".")
		{
			if (labelLen == 0 || prevChar == "-") return false;
			labelLen = 0;
		}
		else if (IsAsciiAlphaNum(ch) || ch == "-")
		{
			if (labelLen == 0 && ch == "-") return false;
			labelLen++;
			if (labelLen > 63) return false;
		}
		else
		{
			return false;
		}
		prevChar = ch;
	}

	if (labelLen == 0 || prevChar == "-") return false;
	return true;
}

bool IsAllAsciiDigits(string text)
{
	int len = text.length();
	if (len == 0) return false;
	for (int i = 0; i < len; i++)
	{
		if (DigitValue(text.substr(i, 1)) < 0) return false;
	}
	return true;
}

bool IsHexNumericLabel(string labelLower)
{
	int len = labelLower.length();
	if (len < 3) return false;
	if (labelLower.substr(0, 2) != "0x") return false;
	for (int i = 2; i < len; i++)
	{
		if (!IsHexDigit(labelLower.substr(i, 1))) return false;
	}
	return true;
}

bool IsNumericOrHexIpv4LikeHost(string hostLower)
{
	int len = hostLower.length();
	if (len == 0) return false;

	array<string> labels;
	int pos = 0;
	while (pos <= len)
	{
		int dotIdx = hostLower.find(".", pos);
		if (dotIdx < 0)
		{
			labels.insertLast(hostLower.substr(pos));
			break;
		}
		labels.insertLast(hostLower.substr(pos, dotIdx - pos));
		pos = dotIdx + 1;
	}

	int count = labels.size();
	if (count == 0) return false;

	if (IsAllAsciiDigits(labels[count - 1])) return true;

	if (count >= 1 && count <= 4)
	{
		bool allNumericOrHex = true;
		for (int i = 0; i < count; i++)
		{
			string lbl = labels[i];
			if (lbl.empty() || (!IsAllAsciiDigits(lbl) && !IsHexNumericLabel(lbl)))
			{
				allNumericOrHex = false;
				break;
			}
		}
		if (allNumericOrHex) return true;
	}

	return false;
}

bool IsValidUrlPath(string path)
{
	int len = path.length();
	string allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/._-~:@!$&'()*+,;=%";
	for (int i = 0; i < len; i++)
	{
		string ch = path.substr(i, 1);
		if (allowed.find(ch) < 0) return false;

		if (ch == "%")
		{
			if (i + 2 >= len) return false;
			int hi = HexDigitValue(path.substr(i + 1, 1));
			int lo = HexDigitValue(path.substr(i + 2, 1));
			if (hi < 0 || lo < 0) return false;

			int byteVal = hi * 16 + lo;
			if (byteVal < 33 || byteVal > 126) return false;
			if (byteVal == 37 || byteVal == 46 || byteVal == 47 || byteVal == 92 || byteVal == 63 || byteVal == 35) return false;
			i += 2;
		}
	}
	return true;
}

bool IsValidIPv4(string host)
{
	int len = host.length();
	if (len < 7 || len > 15) return false;

	int octets = 0;
	int pos = 0;
	while (pos < len)
	{
		int dotIdx = host.find(".", pos);
		string part = dotIdx < 0 ? host.substr(pos) : host.substr(pos, dotIdx - pos);
		int partLen = part.length();
		if (partLen == 0 || partLen > 3) return false;
		if (partLen > 1 && part.substr(0, 1) == "0") return false;

		int val = 0;
		for (int i = 0; i < partLen; i++)
		{
			int d = DigitValue(part.substr(i, 1));
			if (d < 0) return false;
			val = val * 10 + d;
		}
		if (val > 255) return false;

		octets++;
		if (dotIdx < 0) break;
		pos = dotIdx + 1;
		if (pos >= len) return false;
	}

	return octets == 4;
}

bool CountIPv6Groups(string part, bool allowIPv4Tail, int &out groupCount)
{
	groupCount = 0;
	if (part.empty()) return true;
	int len = part.length();
	if (part.substr(0, 1) == ":" || part.substr(len - 1, 1) == ":") return false;

	int pos = 0;
	while (pos < len)
	{
		int colonIdx = part.find(":", pos);
		string seg = colonIdx < 0 ? part.substr(pos) : part.substr(pos, colonIdx - pos);
		if (seg.empty()) return false;

		if (seg.find(".") >= 0)
		{
			if (colonIdx >= 0 || !allowIPv4Tail || !IsValidIPv4(seg)) return false;
			groupCount += 2;
		}
		else
		{
			int segLen = seg.length();
			if (segLen == 0 || segLen > 4) return false;
			for (int i = 0; i < segLen; i++)
			{
				if (!IsHexDigit(seg.substr(i, 1))) return false;
			}
			groupCount += 1;
		}

		if (colonIdx < 0) break;
		pos = colonIdx + 1;
	}

	return true;
}

bool IsValidIPv6Literal(string innerLower)
{
	int len = innerLower.length();
	if (len < 2 || len > 45) return false;
	if (innerLower.find(":") < 0) return false;
	if (innerLower.find(":::") >= 0) return false;

	int doubleColon = innerLower.find("::");
	if (doubleColon < 0)
	{
		int count = 0;
		return CountIPv6Groups(innerLower, true, count) && count == 8;
	}

	if (innerLower.find("::", doubleColon + 2) >= 0) return false;
	string leftPart = innerLower.substr(0, doubleColon);
	string rightPart = innerLower.substr(doubleColon + 2);
	int leftCount = 0;
	int rightCount = 0;
	if (!CountIPv6Groups(leftPart, false, leftCount)) return false;
	if (!CountIPv6Groups(rightPart, true, rightCount)) return false;
	return (leftCount + rightCount) < 8;
}

bool IsAsciiVChar(string ch)
{
	if (ch.length() != 1) return false;
	string vchars = "!\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~";
	return vchars.find(ch) >= 0;
}

bool IsAsciiHeaderChar(string ch)
{
	return ch == " " || IsAsciiVChar(ch);
}

bool IsAsciiByte(string ch)
{
	return IsAsciiHeaderChar(ch) || IsControlChar(ch);
}

string SanitizeApiKey(string raw)
{
	string key = raw;
	key = TrimWhitespace(key);
	int len = key.length();
	if (len == 0 || len > 4096) return "";
	for (int i = 0; i < len; i++)
	{
		if (!IsAsciiVChar(key.substr(i, 1))) return "";
	}
	return key;
}

string SanitizeHeaderValue(string raw)
{
	string value = raw;
	value = TrimWhitespace(value);
	int len = value.length();
	if (len == 0 || len > 8192) return "";
	for (int i = 0; i < len; i++)
	{
		if (!IsAsciiHeaderChar(value.substr(i, 1))) return "";
	}
	return value;
}

bool IsValidHeaderName(string name)
{
	int len = name.length();
	if (len == 0) return false;
	string allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789!#$%&'*+-.^_`|~";
	for (int i = 0; i < len; i++)
	{
		if (allowed.find(name.substr(i, 1)) < 0) return false;
	}
	return true;
}

bool AppendSanitizedHeader(string &inout headers, string name, string value)
{
	if (!IsValidHeaderName(name)) return false;
	string safeValue = SanitizeHeaderValue(value);
	if (safeValue.empty()) return false;
	headers += name + ": " + safeValue + "\r\n";
	return true;
}

string GetEffectiveUserAgent()
{
	string ua = SanitizeHeaderValue(UserAgent);
	if (ua.empty()) return "PotPlayer-LMStudio-Translate/2.0";
	return ua;
}

string SanitizeModelName(string raw)
{
	string model = StripControlChars(raw);
	model = TrimWhitespace(model);
	return model;
}

string SanitizeLangName(string raw)
{
	string lang = StripControlChars(raw);
	lang = TrimWhitespace(lang);
	return lang;
}

string GetEffectiveModel()
{
	string model = SanitizeModelName(runtime_model);
	if (model.empty())
	{
		model = SanitizeModelName(DefaultModel);
	}
	return model;
}

bool IsRedactionBoundary(string ch)
{
	if (ch.length() != 1) return false;
	if (IsControlChar(ch)) return true;
	string chars = " \t\r\n\"';,&?([{<=:/\\_`>|@~";
	return chars.find(ch) >= 0;
}

bool IsRedactionBoundaryAt(string text, int idx)
{
	if (idx <= 0) return true;
	string prev = text.substr(idx - 1, 1);
	if (IsRedactionBoundary(prev)) return true;
	if (idx >= 2 && (prev == "n" || prev == "r" || prev == "t"))
	{
		int bsCount = 0;
		int p = idx - 2;
		while (p >= 0 && text.substr(p, 1) == "\\")
		{
			bsCount++;
			p--;
		}
		if ((bsCount % 2) == 1) return true;
	}
	return false;
}

bool IsSecretDelimiter(string ch)
{
	if (ch.length() != 1) return false;
	string chars = " \t\r\n\"';,&#)]}>\\`";
	return chars.find(ch) >= 0;
}

bool IsAuthScheme(string tokenLower)
{
	return tokenLower == "bearer" || tokenLower == "basic" || tokenLower == "token" || tokenLower == "apikey" || tokenLower == "api-key" || tokenLower == "digest" || tokenLower == "aws4-hmac-sha256" || tokenLower == "hmac" || tokenLower == "negotiate" || tokenLower == "ntlm" || tokenLower == "oauth";
}

string ReplaceAllCaseInsensitive(string text, string needle, string replacement)
{
	if (text.empty() || needle.empty()) return text;

	string needleLower = ToAsciiLower(needle);
	string lower = ToAsciiLower(text);

	string ret = "";
	int pos = 0;
	int needleLen = needleLower.length();

	while (pos < text.length())
	{
		int idx = lower.find(needleLower, pos);
		if (idx < 0)
		{
			ret += text.substr(pos);
			break;
		}

		ret += text.substr(pos, idx - pos);
		ret += replacement;
		pos = idx + needleLen;
	}

	return ret;
}

string RedactTokenWithPrefix(string text, string prefixLower, int minSuffixLen = 1)
{
	if (text.empty() || prefixLower.empty()) return text;

	string mask = "[REDACTED]";
	string secretDelim = " \t\r\n\"';,&#)]}>\\`";
	string lower = ToAsciiLower(text);
	string outText = "";
	int outPos = 0;
	int pos = 0;
	int len = text.length();
	int prefixLen = prefixLower.length();

	while (pos < len)
	{
		int idx = lower.find(prefixLower, pos);
		if (idx < 0) break;

		if (idx > 0 && !IsRedactionBoundaryAt(text, idx))
		{
			pos = idx + prefixLen;
			continue;
		}

		int valueEnd = idx + prefixLen;
		while (valueEnd < len)
		{
			string ch = text.substr(valueEnd, 1);
			if (secretDelim.find(ch) >= 0) break;
			valueEnd++;
		}

		if (valueEnd - (idx + prefixLen) >= minSuffixLen)
		{
			outText += text.substr(outPos, idx - outPos) + mask;
			outPos = valueEnd;
			pos = valueEnd;
		}
		else
		{
			pos = idx + prefixLen;
		}
	}

	if (outPos == 0) return text;
	outText += text.substr(outPos);
	return outText;
}

string RedactAfterPrefix(string text, string prefixLower, bool requireBoundary, bool preserveAuthScheme, bool redactFullHeaderValue = false)
{
	if (text.empty() || prefixLower.empty()) return text;

	int len = text.length();
	int prefixLen = prefixLower.length();

	string sepChar = "";
	string keyPart = prefixLower;
	string keyQuote = "";
	string innerKey = "";
	if (prefixLen >= 2)
	{
		string lastCh = prefixLower.substr(prefixLen - 1, 1);
		if (lastCh == ":" || lastCh == "=")
		{
			sepChar = lastCh;
			keyPart = prefixLower.substr(0, prefixLen - 1);
			int kpLen = keyPart.length();
			if (kpLen >= 3)
			{
				string firstCh = keyPart.substr(0, 1);
				string endCh = keyPart.substr(kpLen - 1, 1);
				if ((firstCh == "\"" || firstCh == "'") && firstCh == endCh)
				{
					keyQuote = firstCh;
					innerKey = keyPart.substr(1, kpLen - 2);
				}
			}
		}
	}

	bool hasSep = !sepChar.empty() && text.find(sepChar) >= 0;
	string encodedSepLower = "";
	bool hasEncodedSep = false;
	if (sepChar == "=" && (text.find("%3D") >= 0 || text.find("%3d") >= 0))
	{
		encodedSepLower = "%3d";
		hasEncodedSep = true;
	}
	else if (sepChar == ":" && (text.find("%3A") >= 0 || text.find("%3a") >= 0))
	{
		encodedSepLower = "%3a";
		hasEncodedSep = true;
	}
	if (!sepChar.empty() && !hasSep && !hasEncodedSep) return text;
	if (!keyQuote.empty() && text.find(keyQuote) < 0) return text;

	string mask = "[REDACTED]";
	string secretDelim = " \t\r\n\"';,&#)]}>\\`";
	string boundaryChars = " \t\r\n\"';,&?([{<=:/\\_`>|@~";
	string lower = ToAsciiLower(text);
	bool hasBackslash = (text.find("\\") >= 0);
	string quotedNeedle = keyQuote.empty() ? "" : (keyQuote + innerKey);

	string outText = "";
	int outPos = 0;
	int pos = 0;
	int quoteScanPos = 0;
	bool inDoubleQuote = false;
	bool inSingleQuote = false;
	bool inEscDoubleQuote = false;
	bool inEscSingleQuote = false;

	while (pos < len)
	{
		int matchStart = -1;
		int matchEnd = -1;

		if (!keyQuote.empty())
		{
			int qIdx = lower.find(quotedNeedle, pos);
			if (qIdx < 0) break;

			int idx = qIdx + 1;
			int openQuoteStart = qIdx;
			bool escapedKeyQuote = false;
			if (qIdx >= 1 && text.substr(qIdx - 1, 1) == "\\")
			{
				int bsCount = 0;
				int p = qIdx - 1;
				while (p >= 0 && text.substr(p, 1) == "\\")
				{
					bsCount++;
					p--;
				}
				if ((bsCount % 2) == 1)
				{
					openQuoteStart = qIdx - 1;
					escapedKeyQuote = true;
				}
			}

			if (requireBoundary && openQuoteStart > 0 && !IsRedactionBoundaryAt(text, openQuoteStart))
			{
				pos = idx + innerKey.length();
				continue;
			}

			int afterInner = idx + innerKey.length();
			int closePos = afterInner;
			while (closePos + 1 < len && text.substr(closePos, 2) == "\\\\")
			{
				closePos += 2;
			}
			int afterCloseQuote = -1;
			if (escapedKeyQuote)
			{
				if (closePos + 1 < len && text.substr(closePos, 2) == "\\" + keyQuote)
				{
					afterCloseQuote = closePos + 2;
				}
			}
			else
			{
				if (closePos < len && text.substr(closePos, 1) == keyQuote)
				{
					afterCloseQuote = closePos + 1;
				}
			}

			if (afterCloseQuote < 0)
			{
				pos = afterInner;
				continue;
			}

			int sepPos = afterCloseQuote;
			while (sepPos < len && (text.substr(sepPos, 1) == " " || text.substr(sepPos, 1) == "\t"))
			{
				sepPos++;
			}
			int sepLen = 0;
			if (sepPos < len && text.substr(sepPos, 1) == sepChar) sepLen = 1;
			else if (hasEncodedSep && sepPos + 2 < len && lower.substr(sepPos, 3) == encodedSepLower) sepLen = 3;
			if (sepLen == 0)
			{
				pos = afterCloseQuote;
				continue;
			}

			matchStart = openQuoteStart;
			matchEnd = sepPos + sepLen;
		}
		else if (!sepChar.empty())
		{
			int idx = lower.find(keyPart, pos);
			if (idx < 0) break;

			if (requireBoundary && idx > 0 && boundaryChars.find(text.substr(idx - 1, 1)) < 0 && !IsRedactionBoundaryAt(text, idx))
			{
				pos = idx + 1;
				continue;
			}

			int sepPos = idx + keyPart.length();
			if (idx > 0 && text.substr(idx - 1, 1) == "`" && sepPos < len && text.substr(sepPos, 1) == "`")
			{
				sepPos++;
			}
			while (sepPos < len && (text.substr(sepPos, 1) == " " || text.substr(sepPos, 1) == "\t"))
			{
				sepPos++;
			}
			int sepLen = 0;
			if (sepPos < len && text.substr(sepPos, 1) == sepChar) sepLen = 1;
			else if (hasEncodedSep && sepPos + 2 < len && lower.substr(sepPos, 3) == encodedSepLower) sepLen = 3;
			if (sepLen == 0)
			{
				pos = idx + keyPart.length();
				continue;
			}

			matchStart = idx;
			matchEnd = sepPos + sepLen;
		}
		else
		{
			int idx = lower.find(prefixLower, pos);
			if (idx < 0) break;

			if (requireBoundary && idx > 0 && boundaryChars.find(text.substr(idx - 1, 1)) < 0 && !IsRedactionBoundaryAt(text, idx))
			{
				pos = idx + 1;
				continue;
			}

			matchStart = idx;
			matchEnd = idx + prefixLen;
		}

		int valueStart = matchEnd;
		while (valueStart < len)
		{
			string ch = text.substr(valueStart, 1);
			if (ch == " " || ch == "\t") valueStart++;
			else break;
		}

		int unquotedValueStart = valueStart;
		string openQuote = "";
		if (valueStart + 1 < len && (text.substr(valueStart, 2) == "\\\"" || text.substr(valueStart, 2) == "\\'"))
		{
			openQuote = text.substr(valueStart, 2);
			valueStart += 2;
			while (valueStart < len)
			{
				string ch = text.substr(valueStart, 1);
				if (ch == " " || ch == "\t") valueStart++;
				else break;
			}
		}
		else if (valueStart < len)
		{
			string qch = text.substr(valueStart, 1);
			if (qch == "\"" || qch == "'" || qch == "`")
			{
				unquotedValueStart = valueStart;
				openQuote = qch;
				valueStart++;
				while (valueStart < len)
				{
					string ch = text.substr(valueStart, 1);
					if (ch == " " || ch == "\t") valueStart++;
					else break;
				}
			}
		}

		if (preserveAuthScheme)
		{
			int schemeEnd = valueStart;
			int schemeMax = valueStart + 16;
			if (schemeMax > len) schemeMax = len;
			while (schemeEnd < schemeMax)
			{
				string ch = text.substr(schemeEnd, 1);
				if (secretDelim.find(ch) >= 0) break;
				schemeEnd++;
			}

			if (schemeEnd - valueStart >= 4 && schemeEnd < len)
			{
				string nextCh = text.substr(schemeEnd, 1);
				if (nextCh == " " || nextCh == "\t")
				{
					string scheme = ToAsciiLower(text.substr(valueStart, schemeEnd - valueStart));
					if (IsAuthScheme(scheme))
					{
						valueStart = schemeEnd;
						while (valueStart < len)
						{
							string ch = text.substr(valueStart, 1);
							if (ch == " " || ch == "\t") valueStart++;
							else break;
						}

						if (openQuote.empty())
						{
							unquotedValueStart = valueStart;
							if (valueStart + 1 < len && (text.substr(valueStart, 2) == "\\\"" || text.substr(valueStart, 2) == "\\'"))
							{
								openQuote = text.substr(valueStart, 2);
								valueStart += 2;
								while (valueStart < len)
								{
									string ch = text.substr(valueStart, 1);
									if (ch == " " || ch == "\t") valueStart++;
									else break;
								}
							}
							else if (valueStart < len)
							{
								string postSchemeQuote = text.substr(valueStart, 1);
								if (postSchemeQuote == "\"" || postSchemeQuote == "'" || postSchemeQuote == "`")
								{
									unquotedValueStart = valueStart;
									openQuote = postSchemeQuote;
									valueStart++;
									while (valueStart < len)
									{
										string ch = text.substr(valueStart, 1);
										if (ch == " " || ch == "\t") valueStart++;
										else break;
									}
								}
							}
						}
					}
				}
			}
		}

		if (hasBackslash && openQuote.empty() && !redactFullHeaderValue && valueStart < len && text.substr(valueStart, 1) == "\\")
		{
			int bsSkip = valueStart;
			while (bsSkip + 1 < len && text.substr(bsSkip, 2) == "\\\\")
			{
				bsSkip += 2;
			}
			if (bsSkip + 1 < len && (text.substr(bsSkip, 2) == "\\\"" || text.substr(bsSkip, 2) == "\\'"))
			{
				openQuote = text.substr(bsSkip, 2);
				valueStart = bsSkip + 2;
				while (valueStart < len)
				{
					string ch = text.substr(valueStart, 1);
					if (ch == " " || ch == "\t") valueStart++;
					else break;
				}
			}
			else if (bsSkip < len)
			{
				string afterBs = text.substr(bsSkip, 1);
				if (afterBs == "\\" && bsSkip + 1 < len)
				{
					string nextAfterBs = text.substr(bsSkip + 1, 1);
					string jsonEscChars = "nrtbfux";
					if (secretDelim.find(nextAfterBs) < 0 && jsonEscChars.find(ToAsciiLower(nextAfterBs)) < 0)
					{
						valueStart = bsSkip + 1;
					}
				}
				else if (secretDelim.find(afterBs) < 0)
				{
					valueStart = bsSkip;
				}
			}
		}

		int valueEnd = valueStart;
		if (openQuote.length() == 2 && (!redactFullHeaderValue || !keyQuote.empty()))
		{
			while (valueEnd < len)
			{
				if (valueEnd + 3 < len && text.substr(valueEnd, 4) == "\\\\" + openQuote)
				{
					valueEnd += 4;
					continue;
				}
				if (valueEnd + 1 < len && text.substr(valueEnd, 2) == openQuote) break;
				if (valueEnd + 1 < len && text.substr(valueEnd, 2) == "\\\\")
				{
					valueEnd += 2;
					continue;
				}
				string ch = text.substr(valueEnd, 1);
				if (ch == "\r" || ch == "\n" || IsControlChar(ch)) break;
				if ((openQuote == "\\\"" && ch == "\"") || (openQuote == "\\'" && ch == "'")) break;
				valueEnd++;
			}
		}
		else if (redactFullHeaderValue)
		{
			string closeQuote = keyQuote.empty() ? "" : openQuote;
			if (closeQuote.empty())
			{
				while (quoteScanPos < matchStart)
				{
					string qch = text.substr(quoteScanPos, 1);
					if (qch == "\r" || qch == "\n" || (IsControlChar(qch) && qch != "\t"))
					{
						inDoubleQuote = false;
						inSingleQuote = false;
						inEscDoubleQuote = false;
						inEscSingleQuote = false;
						quoteScanPos++;
						continue;
					}
					if (inDoubleQuote)
					{
						if (qch == "\\" && quoteScanPos + 1 < matchStart)
						{
							string nextQ = text.substr(quoteScanPos + 1, 1);
							if (nextQ != "\r" && nextQ != "\n" && !IsControlChar(nextQ))
							{
								quoteScanPos += 2;
								continue;
							}
						}
						if (qch == "\"") inDoubleQuote = false;
						quoteScanPos++;
						continue;
					}
					if (inSingleQuote)
					{
						if (qch == "\\" && quoteScanPos + 1 < matchStart)
						{
							string nextQ = text.substr(quoteScanPos + 1, 1);
							if (nextQ != "\r" && nextQ != "\n" && !IsControlChar(nextQ))
							{
								quoteScanPos += 2;
								continue;
							}
						}
						if (qch == "'") inSingleQuote = false;
						quoteScanPos++;
						continue;
					}
					if (qch == "\\" && quoteScanPos + 1 < matchStart)
					{
						string nextQ = text.substr(quoteScanPos + 1, 1);
						if (nextQ != "\r" && nextQ != "\n" && !IsControlChar(nextQ))
						{
							string pair = text.substr(quoteScanPos, 2);
							if (pair == "\\\"" && !inEscSingleQuote)
							{
								inEscDoubleQuote = !inEscDoubleQuote;
								quoteScanPos += 2;
								continue;
							}
							if (pair == "\\'" && !inEscDoubleQuote)
							{
								inEscSingleQuote = !inEscSingleQuote;
								quoteScanPos += 2;
								continue;
							}
							quoteScanPos += 2;
							continue;
						}
					}
					if (!inEscDoubleQuote && !inEscSingleQuote)
					{
						if (qch == "\"") inDoubleQuote = true;
						else if (qch == "'" && (quoteScanPos == 0 || !IsAsciiAlphaNum(ToAsciiLower(text.substr(quoteScanPos - 1, 1))))) inSingleQuote = true;
					}
					quoteScanPos++;
				}

				if (inDoubleQuote) closeQuote = "\"";
				else if (inSingleQuote) closeQuote = "'";
				else if (inEscDoubleQuote) closeQuote = "\\\"";
				else if (inEscSingleQuote) closeQuote = "\\'";
			}

			bool sameQuoteFamily = (closeQuote == openQuote) ||
				(closeQuote == "\\\"" && openQuote == "\"") ||
				(closeQuote == "\\'" && openQuote == "'");
			if (keyQuote.empty() && !openQuote.empty() && !sameQuoteFamily)
			{
				valueStart = unquotedValueStart;
				valueEnd = valueStart;
			}

			while (valueEnd < len)
			{
				if (closeQuote.length() == 2)
				{
					if (valueEnd + 3 < len && text.substr(valueEnd, 4) == "\\\\" + closeQuote)
					{
						valueEnd += 4;
						continue;
					}
					if (valueEnd + 1 < len && text.substr(valueEnd, 2) == closeQuote) break;
					if (valueEnd + 1 < len && text.substr(valueEnd, 2) == "\\\\")
					{
						valueEnd += 2;
						continue;
					}
				}
				string ch = text.substr(valueEnd, 1);
				if (ch == "\r" || ch == "\n" || IsControlChar(ch)) break;
				if ((closeQuote == "\\\"" && ch == "\"") || (closeQuote == "\\'" && ch == "'")) break;
				if (closeQuote.length() == 1)
				{
					if (closeQuote != "`" && ch == "\\" && valueEnd + 1 < len)
					{
						string nextCh = text.substr(valueEnd + 1, 1);
						if (nextCh != "\r" && nextCh != "\n" && !IsControlChar(nextCh))
						{
							valueEnd += 2;
							continue;
						}
					}
					if (ch == closeQuote) break;
				}
				valueEnd++;
			}
		}
		else if (!openQuote.empty())
		{
			while (valueEnd < len)
			{
				string ch = text.substr(valueEnd, 1);
				if (ch == "\r" || ch == "\n" || IsControlChar(ch)) break;
				if (openQuote != "`" && ch == "\\" && valueEnd + 1 < len)
				{
					string nextCh = text.substr(valueEnd + 1, 1);
					if (nextCh != "\r" && nextCh != "\n" && !IsControlChar(nextCh))
					{
						valueEnd += 2;
						continue;
					}
				}
				if (ch == openQuote) break;
				valueEnd++;
			}
		}
		else
		{
			while (valueEnd < len)
			{
				string ch = text.substr(valueEnd, 1);
				if (ch == "[" && valueEnd + mask.length() <= len && text.substr(valueEnd, mask.length()) == mask)
				{
					valueEnd += mask.length();
					continue;
				}
				if (secretDelim.find(ch) >= 0) break;
				valueEnd++;
			}
		}

		if (valueEnd > valueStart)
		{
			if (!redactFullHeaderValue && openQuote.empty() && !sepChar.empty() && keyQuote.empty())
			{
				int valLen = valueEnd - valueStart;
				if (valLen == keyPart.length() + 1 && lower.substr(valueStart, valLen) == keyPart + sepChar)
				{
					pos = valueStart;
					continue;
				}
			}
			bool alreadyMasked = false;
			if (valueEnd - valueStart == mask.length())
			{
				alreadyMasked = (text.substr(valueStart, valueEnd - valueStart) == mask);
			}
			if (!alreadyMasked)
			{
				outText += text.substr(outPos, valueStart - outPos) + mask;
				outPos = valueEnd;
			}
			pos = valueEnd;
		}
		else
		{
			pos = valueStart > matchStart ? valueStart : matchStart + 1;
		}
	}

	if (outPos == 0) return text;
	outText += text.substr(outPos);
	return outText;
}

bool IsUrlAuthorityEnd(string ch)
{
	return ch == "/" || ch == "?" || ch == "#" || ch == "\\" || ch == " " || ch == "\t" || ch == "\r" || ch == "\n" || ch == "\"" || ch == "<" || ch == ">" || ch == "{" || ch == "}" || ch == "]" || IsControlChar(ch);
}

string RedactUrlUserInfo(string text)
{
	string mask = "[REDACTED]";
	string outText = "";
	int outPos = 0;
	int pos = 0;
	int len = text.length();

	while (pos < len)
	{
		int plainSep = text.find("://", pos);
		int escapedSep = text.find(":\\/\\/", pos);
		int schemeSep = -1;
		int sepLen = 0;

		if (plainSep >= 0 && (escapedSep < 0 || plainSep < escapedSep))
		{
			schemeSep = plainSep;
			sepLen = 3;
		}
		else if (escapedSep >= 0)
		{
			schemeSep = escapedSep;
			sepLen = 5;
		}
		else
		{
			break;
		}

		int authorityStart = schemeSep + sepLen;
		int authorityEnd = authorityStart;
		while (authorityEnd < len)
		{
			if (IsUrlAuthorityEnd(text.substr(authorityEnd, 1))) break;
			authorityEnd++;
		}

		string authority = text.substr(authorityStart, authorityEnd - authorityStart);
		int atIdx = -1;
		int searchPos = 0;
		while (searchPos < authority.length())
		{
			int found = authority.find("@", searchPos);
			if (found < 0) break;
			atIdx = found;
			searchPos = found + 1;
		}

		if (atIdx > 0)
		{
			string userInfo = text.substr(authorityStart, atIdx);
			if (userInfo != mask)
			{
				outText += text.substr(outPos, authorityStart - outPos) + mask;
				outPos = authorityStart + atIdx;
			}
		}

		pos = authorityEnd > authorityStart ? authorityEnd : authorityStart;
	}

	if (outPos == 0) return text;
	outText += text.substr(outPos);
	return outText;
}

string RedactSecrets(string message)
{
	if (message.empty()) return message;

	if (!api_key.empty())
	{
		message.replace(api_key, "[REDACTED]");
		if (api_key.length() >= 8)
		{
			message = ReplaceAllCaseInsensitive(message, api_key, "[REDACTED]");
		}

		string escapedKey = EscapeJson(api_key);
		if (!escapedKey.empty() && escapedKey != api_key)
		{
			message.replace(escapedKey, "[REDACTED]");
			if (escapedKey.length() >= 8)
			{
				message = ReplaceAllCaseInsensitive(message, escapedKey, "[REDACTED]");
			}
		}

		string cleanedKey = StripControlChars(api_key);
		cleanedKey = TrimWhitespace(cleanedKey);
		if (!cleanedKey.empty() && cleanedKey != api_key)
		{
			message.replace(cleanedKey, "[REDACTED]");
			if (cleanedKey.length() >= 8)
			{
				message = ReplaceAllCaseInsensitive(message, cleanedKey, "[REDACTED]");
			}

			string escapedCleanedKey = EscapeJson(cleanedKey);
			if (!escapedCleanedKey.empty() && escapedCleanedKey != cleanedKey && escapedCleanedKey != escapedKey)
			{
				message.replace(escapedCleanedKey, "[REDACTED]");
				if (escapedCleanedKey.length() >= 8)
				{
					message = ReplaceAllCaseInsensitive(message, escapedCleanedKey, "[REDACTED]");
				}
			}
		}
	}

	message = RedactUrlUserInfo(message);
	message = RedactTokenWithPrefix(message, "sk-lm-");
	message = RedactTokenWithPrefix(message, "sk-or-");
	message = RedactTokenWithPrefix(message, "sk-proj-");
	message = RedactTokenWithPrefix(message, "sk-ant-");
	message = RedactTokenWithPrefix(message, "sk-svcacct-");
	message = RedactTokenWithPrefix(message, "gsk_");
	message = RedactTokenWithPrefix(message, "hf_");
	message = RedactTokenWithPrefix(message, "xai-");
	message = RedactTokenWithPrefix(message, "ghp_");
	message = RedactTokenWithPrefix(message, "gho_");
	message = RedactTokenWithPrefix(message, "github_pat_");
	message = RedactTokenWithPrefix(message, "sk-", 16);
	message = RedactAfterPrefix(message, "authorization:", true, true, true);
	message = RedactAfterPrefix(message, "\"authorization\":", true, true, true);
	message = RedactAfterPrefix(message, "'authorization':", true, true, true);
	message = RedactAfterPrefix(message, "proxy-authorization:", true, true, true);
	message = RedactAfterPrefix(message, "\"proxy-authorization\":", true, true, true);
	message = RedactAfterPrefix(message, "'proxy-authorization':", true, true, true);
	message = RedactAfterPrefix(message, "proxy_authorization:", true, true, true);
	message = RedactAfterPrefix(message, "\"proxy_authorization\":", true, true, true);
	message = RedactAfterPrefix(message, "'proxy_authorization':", true, true, true);
	message = RedactAfterPrefix(message, "cookie:", true, false, true);
	message = RedactAfterPrefix(message, "\"cookie\":", true, false, true);
	message = RedactAfterPrefix(message, "'cookie':", true, false, true);
	message = RedactAfterPrefix(message, "set-cookie:", true, false, true);
	message = RedactAfterPrefix(message, "\"set-cookie\":", true, false, true);
	message = RedactAfterPrefix(message, "'set-cookie':", true, false, true);
	message = RedactAfterPrefix(message, "x-api-key:", true, true);
	message = RedactAfterPrefix(message, "\"x-api-key\":", true, true);
	message = RedactAfterPrefix(message, "'x-api-key':", true, true);
	message = RedactAfterPrefix(message, "api-key:", true, true);
	message = RedactAfterPrefix(message, "\"api-key\":", true, true);
	message = RedactAfterPrefix(message, "'api-key':", true, true);
	message = RedactAfterPrefix(message, "api_key:", true, true);
	message = RedactAfterPrefix(message, "\"api_key\":", true, true);
	message = RedactAfterPrefix(message, "'api_key':", true, true);
	message = RedactAfterPrefix(message, "apikey:", true, true);
	message = RedactAfterPrefix(message, "\"apikey\":", true, true);
	message = RedactAfterPrefix(message, "'apikey':", true, true);
	message = RedactAfterPrefix(message, "x-auth-token:", true, true);
	message = RedactAfterPrefix(message, "\"x-auth-token\":", true, true);
	message = RedactAfterPrefix(message, "'x-auth-token':", true, true);
	message = RedactAfterPrefix(message, "access_token:", true, true);
	message = RedactAfterPrefix(message, "\"access_token\":", true, true);
	message = RedactAfterPrefix(message, "'access_token':", true, true);
	message = RedactAfterPrefix(message, "auth_token:", true, true);
	message = RedactAfterPrefix(message, "\"auth_token\":", true, true);
	message = RedactAfterPrefix(message, "'auth_token':", true, true);
	message = RedactAfterPrefix(message, "refresh_token:", true, true);
	message = RedactAfterPrefix(message, "\"refresh_token\":", true, true);
	message = RedactAfterPrefix(message, "'refresh_token':", true, true);
	message = RedactAfterPrefix(message, "client_secret:", true, false);
	message = RedactAfterPrefix(message, "\"client_secret\":", true, false);
	message = RedactAfterPrefix(message, "'client_secret':", true, false);
	message = RedactAfterPrefix(message, "token:", true, true);
	message = RedactAfterPrefix(message, "\"token\":", true, true);
	message = RedactAfterPrefix(message, "'token':", true, true);
	message = RedactAfterPrefix(message, "secret:", true, false);
	message = RedactAfterPrefix(message, "\"secret\":", true, false);
	message = RedactAfterPrefix(message, "'secret':", true, false);
	message = RedactAfterPrefix(message, "password:", true, false);
	message = RedactAfterPrefix(message, "\"password\":", true, false);
	message = RedactAfterPrefix(message, "'password':", true, false);
	message = RedactAfterPrefix(message, "passwd:", true, false);
	message = RedactAfterPrefix(message, "\"passwd\":", true, false);
	message = RedactAfterPrefix(message, "'passwd':", true, false);
	message = RedactAfterPrefix(message, "bearer:", true, true);
	message = RedactAfterPrefix(message, "\"bearer\":", true, true);
	message = RedactAfterPrefix(message, "'bearer':", true, true);
	message = RedactAfterPrefix(message, "authorization=", true, true);
	message = RedactAfterPrefix(message, "\"authorization\"=", true, true);
	message = RedactAfterPrefix(message, "'authorization'=", true, true);
	message = RedactAfterPrefix(message, "proxy-authorization=", true, true);
	message = RedactAfterPrefix(message, "\"proxy-authorization\"=", true, true);
	message = RedactAfterPrefix(message, "'proxy-authorization'=", true, true);
	message = RedactAfterPrefix(message, "proxy_authorization=", true, true);
	message = RedactAfterPrefix(message, "\"proxy_authorization\"=", true, true);
	message = RedactAfterPrefix(message, "'proxy_authorization'=", true, true);
	message = RedactAfterPrefix(message, "cookie=", true, false);
	message = RedactAfterPrefix(message, "\"cookie\"=", true, false);
	message = RedactAfterPrefix(message, "'cookie'=", true, false);
	message = RedactAfterPrefix(message, "set-cookie=", true, false);
	message = RedactAfterPrefix(message, "\"set-cookie\"=", true, false);
	message = RedactAfterPrefix(message, "'set-cookie'=", true, false);
	message = RedactAfterPrefix(message, "x-api-key=", true, true);
	message = RedactAfterPrefix(message, "\"x-api-key\"=", true, true);
	message = RedactAfterPrefix(message, "'x-api-key'=", true, true);
	message = RedactAfterPrefix(message, "x-auth-token=", true, true);
	message = RedactAfterPrefix(message, "\"x-auth-token\"=", true, true);
	message = RedactAfterPrefix(message, "'x-auth-token'=", true, true);
	message = RedactAfterPrefix(message, "api_key=", true, true);
	message = RedactAfterPrefix(message, "\"api_key\"=", true, true);
	message = RedactAfterPrefix(message, "'api_key'=", true, true);
	message = RedactAfterPrefix(message, "apikey=", true, true);
	message = RedactAfterPrefix(message, "\"apikey\"=", true, true);
	message = RedactAfterPrefix(message, "'apikey'=", true, true);
	message = RedactAfterPrefix(message, "api-key=", true, true);
	message = RedactAfterPrefix(message, "\"api-key\"=", true, true);
	message = RedactAfterPrefix(message, "'api-key'=", true, true);
	message = RedactAfterPrefix(message, "access_token=", true, true);
	message = RedactAfterPrefix(message, "\"access_token\"=", true, true);
	message = RedactAfterPrefix(message, "'access_token'=", true, true);
	message = RedactAfterPrefix(message, "auth_token=", true, true);
	message = RedactAfterPrefix(message, "\"auth_token\"=", true, true);
	message = RedactAfterPrefix(message, "'auth_token'=", true, true);
	message = RedactAfterPrefix(message, "refresh_token=", true, true);
	message = RedactAfterPrefix(message, "\"refresh_token\"=", true, true);
	message = RedactAfterPrefix(message, "'refresh_token'=", true, true);
	message = RedactAfterPrefix(message, "client_secret=", true, false);
	message = RedactAfterPrefix(message, "\"client_secret\"=", true, false);
	message = RedactAfterPrefix(message, "'client_secret'=", true, false);
	message = RedactAfterPrefix(message, "token=", true, true);
	message = RedactAfterPrefix(message, "\"token\"=", true, true);
	message = RedactAfterPrefix(message, "'token'=", true, true);
	message = RedactAfterPrefix(message, "key=", true, true);
	message = RedactAfterPrefix(message, "\"key\"=", true, true);
	message = RedactAfterPrefix(message, "'key'=", true, true);
	message = RedactAfterPrefix(message, "secret=", true, false);
	message = RedactAfterPrefix(message, "\"secret\"=", true, false);
	message = RedactAfterPrefix(message, "'secret'=", true, false);
	message = RedactAfterPrefix(message, "password=", true, false);
	message = RedactAfterPrefix(message, "\"password\"=", true, false);
	message = RedactAfterPrefix(message, "'password'=", true, false);
	message = RedactAfterPrefix(message, "passwd=", true, false);
	message = RedactAfterPrefix(message, "\"passwd\"=", true, false);
	message = RedactAfterPrefix(message, "'passwd'=", true, false);
	message = RedactAfterPrefix(message, "bearer=", true, true);
	message = RedactAfterPrefix(message, "\"bearer\"=", true, true);
	message = RedactAfterPrefix(message, "'bearer'=", true, true);
	message = RedactAfterPrefix(message, "bearer ", true, false);
	message = RedactAfterPrefix(message, "bearer\t", true, false);
	return message;
}

bool IsUtf8ContinuationByte(string ch)
{
	if (ch.length() != 1 || IsAsciiByte(ch)) return false;
	string enc = ToAsciiLower(HostUrlEncode(ch));
	if (enc.length() == 3 && enc.substr(0, 1) == "%")
	{
		string hi = enc.substr(1, 1);
		return hi == "8" || hi == "9" || hi == "a" || hi == "b";
	}
	return false;
}

string RedactAndCapError(string message)
{
	string safe = RedactSecrets(message);
	if (safe.length() <= 512) return safe;

	int cut = 509;
	if (!IsAsciiByte(safe.substr(cut, 1)))
	{
		string enc = ToAsciiLower(HostUrlEncode(safe.substr(cut, 1)));
		if (enc.length() == 3 && enc.substr(0, 1) == "%")
		{
			while (cut > 0 && IsUtf8ContinuationByte(safe.substr(cut, 1)))
			{
				cut--;
			}
		}
		else
		{
			while (cut > 0 && !IsAsciiByte(safe.substr(cut, 1)))
			{
				cut--;
			}
		}
	}
	return safe.substr(0, cut) + "...";
}

void SetLastError(string message)
{
	last_error = RedactAndCapError(message);
}

string DebugReturn(string message)
{
	if (DebugMode) return RedactAndCapError("[LM Studio translator] " + message);
	return "";
}

string BuildCacheKey(string url, string text, string SrcLang, string DstLang)
{
	return url + "\n" + GetEffectiveModel() + "\n" + SrcLang + "\n" + DstLang + "\n" + text;
}

string GetCachedTranslation(string key)
{
	if (!EnableSubtitleCache || GetEffectiveMaxCacheItems() <= 0) return "";

	for (int i = 0, len = CacheKeys.size(); i < len; i++)
	{
		if (CacheKeys[i] == key) return CacheValues[i];
	}

	return "";
}

void PutCachedTranslation(string key, string value)
{
	int maxItems = GetEffectiveMaxCacheItems();
	if (!EnableSubtitleCache || maxItems <= 0 || key.empty() || value.empty()) return;
	if (key.length() + value.length() > 16384) return;

	for (int i = 0, len = CacheKeys.size(); i < len; i++)
	{
		if (CacheKeys[i] == key)
		{
			CacheValues[i] = value;
			return;
		}
	}

	while (CacheKeys.size() >= maxItems && CacheKeys.size() > 0)
	{
		CacheKeys.removeAt(0);
		CacheValues.removeAt(0);
	}

	CacheKeys.insertLast(key);
	CacheValues.insertLast(value);
}

bool IsAsciiLetter(string ch)
{
	if (ch.length() != 1) return false;
	string letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ";
	return letters.find(ch) >= 0;
}

bool IsHtmlTagNameChar(string ch)
{
	if (ch.length() != 1) return false;
	string chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.:";
	return chars.find(ch) >= 0;
}

bool IsSupportedSubtitleHtmlTag(string tagLower)
{
	return tagLower == "b" || tagLower == "i" || tagLower == "u" || tagLower == "s" ||
		tagLower == "font" || tagLower == "br" || tagLower == "ruby" || tagLower == "rt" ||
		tagLower == "rp" || tagLower == "span" || tagLower == "sub" || tagLower == "sup" ||
		tagLower == "em" || tagLower == "strong" || tagLower == "small" || tagLower == "big" ||
		tagLower == "p" || tagLower == "div" || tagLower == "hr" || tagLower == "mark" ||
		tagLower == "del" || tagLower == "ins" || tagLower == "c" || tagLower == "v" ||
		tagLower == "lang" || tagLower == "a";
}

int FindHtmlTagEnd(string text, int start)
{
	int len = text.length();
	if (start < 0 || start + 2 >= len) return -1;
	if (text.substr(start, 1) != "<") return -1;

	int limit = start + 2048;
	if (limit > len) limit = len;

	int i = start + 1;
	bool closing = false;
	if (text.substr(i, 1) == "/")
	{
		closing = true;
		i++;
		if (i >= limit) return -1;
	}

	int nameStart = i;
	if (!IsAsciiLetter(text.substr(i, 1))) return -1;
	i++;

	while (i < limit && IsHtmlTagNameChar(text.substr(i, 1)))
	{
		i++;
	}

	if (i >= limit) return -1;

	string rawName = text.substr(nameStart, i - nameStart);
	int dotIdx = rawName.find(".");
	string baseName = ToAsciiLower(dotIdx >= 0 ? rawName.substr(0, dotIdx) : rawName);
	if (!IsSupportedSubtitleHtmlTag(baseName)) return -1;

	string sep = text.substr(i, 1);
	if (sep == ">") return i;

	if (closing)
	{
		while (i < limit)
		{
			string ch = text.substr(i, 1);
			if (ch == ">") return i;
			if (ch == " " || ch == "\t") i++;
			else return -1;
		}
		return -1;
	}

	if (sep == "/")
	{
		if (i + 1 < limit && text.substr(i + 1, 1) == ">") return i + 1;
		return -1;
	}

	if (sep != " " && sep != "\t") return -1;

	int attrStart = i;
	string quote = "";
	string prevNonSpace = "";
	bool hasEqualsOutsideQuotes = false;
	while (i < limit)
	{
		string ch = text.substr(i, 1);
		if (ch == "\r" || ch == "\n") return -1;

		if (!quote.empty())
		{
			if (ch == quote) quote = "";
		}
		else
		{
			if (ch == "\"" || (ch == "'" && prevNonSpace == "=")) quote = ch;
			else if (ch == "=") hasEqualsOutsideQuotes = true;
			else if (ch == "<") return -1;
			else if (ch == ">")
			{
				bool endsSelfClosing = (i > attrStart && text.substr(i - 1, 1) == "/");
				if (baseName == "v" || baseName == "lang" || hasEqualsOutsideQuotes || endsSelfClosing) return i;
				return -1;
			}
		}

		if (ch != " " && ch != "\t") prevNonSpace = ch;
		i++;
	}

	return -1;
}

int FindAssTagEnd(string text, int start)
{
	int len = text.length();
	if (start < 0 || start + 2 >= len) return -1;
	if (text.substr(start, 2) != "{\\") return -1;

	int limit = start + 2048;
	if (limit > len) limit = len;

	for (int i = start + 2; i < limit; i++)
	{
		string ch = text.substr(i, 1);
		if (ch == "}") return i;
		if (ch == "{" || ch == "\r" || ch == "\n") return -1;
	}

	return -1;
}

bool IsWindowsPathTokenSpan(string text, int slashPos, int &out tokEnd)
{
	tokEnd = -1;
	int len = text.length();
	if (slashPos < 0 || slashPos >= len) return false;

	int tokStart = slashPos;
	while (tokStart > 0)
	{
		string ch = text.substr(tokStart - 1, 1);
		if (ch == " " || ch == "\t" || ch == "\r" || ch == "\n") break;
		tokStart--;
	}
	tokEnd = slashPos;
	while (tokEnd < len)
	{
		string ch = text.substr(tokEnd, 1);
		if (ch == " " || ch == "\t" || ch == "\r" || ch == "\n") break;
		tokEnd++;
	}

	string tok = text.substr(tokStart, tokEnd - tokStart);
	int start = 0;
	int tLen = tok.length();
	while (start < tLen)
	{
		if (start + 1 < tLen && tok.substr(start, 2) == "{\\")
		{
			int assEnd = FindAssTagEnd(tok, start);
			if (assEnd >= start)
			{
				start = assEnd + 1;
				continue;
			}
		}
		if (tok.substr(start, 1) == "<")
		{
			int htmlEnd = FindHtmlTagEnd(tok, start);
			if (htmlEnd >= start)
			{
				start = htmlEnd + 1;
				continue;
			}
		}
		string ch = tok.substr(start, 1);
		if (ch == "\"" || ch == "'" || ch == "(" || ch == "[" || ch == "{" || ch == "<") start++;
		else break;
	}
	int rem = tLen - start;
	bool isPathPrefix = (rem >= 2 && tok.substr(start, 2) == "\\\\") ||
		(rem >= 3 && IsAsciiLetter(tok.substr(start, 1)) && tok.substr(start + 1, 2) == ":\\");
	if (!isPathPrefix) return false;

	int relSlash = slashPos - tokStart;
	if (relSlash < start) return false;

	// Do not extend Windows path classification past an HTML tag or ASS override block.
	int scanPos = start;
	while (scanPos < relSlash)
	{
		if (tok.substr(scanPos, 1) == "<")
		{
			int tagEnd = FindHtmlTagEnd(tok, scanPos);
			if (tagEnd >= scanPos)
			{
				tokEnd = tokStart + scanPos;
				return false;
			}
		}
		if (scanPos + 1 < tLen && tok.substr(scanPos, 2) == "{\\")
		{
			int assEnd = FindAssTagEnd(tok, scanPos);
			if (assEnd >= scanPos)
			{
				tokEnd = tokStart + scanPos;
				return false;
			}
		}
		scanPos++;
	}

	// Clamp cached tokEnd before any subsequent HTML tag or ASS override in the same token.
	int tailPos = relSlash + 1;
	while (tailPos < tLen)
	{
		if (tok.substr(tailPos, 1) == "<")
		{
			int tagEnd = FindHtmlTagEnd(tok, tailPos);
			if (tagEnd >= tailPos)
			{
				tokEnd = tokStart + tailPos;
				break;
			}
		}
		if (tailPos + 1 < tLen && tok.substr(tailPos, 2) == "{\\")
		{
			int assEnd = FindAssTagEnd(tok, tailPos);
			if (assEnd >= tailPos)
			{
				tokEnd = tokStart + tailPos;
				break;
			}
		}
		tailPos++;
	}

	return true;
}

bool IsWindowsPathToken(string text, int slashPos)
{
	int tokEnd = -1;
	return IsWindowsPathTokenSpan(text, slashPos, tokEnd);
}

int FindAssEscapeStart(string text, int pos, bool hasAssOverride)
{
	int len = text.length();
	int searchPos = pos;
	int cachedTokEnd = -1;
	bool cachedIsPath = false;

	while (searchPos + 1 < len)
	{
		int bs = text.find("\\", searchPos);
		if (bs < 0 || bs + 1 >= len) return -1;

		string nextCh = text.substr(bs + 1, 1);
		bool isMatch = hasAssOverride ? (nextCh == "N" || nextCh == "n" || nextCh == "h") : (nextCh == "N");

		if (isMatch)
		{
			int prevBsCount = 0;
			int back = bs - 1;
			while (back >= 0 && text.substr(back, 1) == "\\")
			{
				prevBsCount++;
				back--;
			}
			if ((prevBsCount % 2) == 0)
			{
				bool isPath = false;
				if (bs < cachedTokEnd)
				{
					isPath = cachedIsPath;
				}
				else
				{
					int tokEnd = -1;
					isPath = IsWindowsPathTokenSpan(text, bs, tokEnd);
					cachedTokEnd = tokEnd;
					cachedIsPath = isPath;
				}
				if (!isPath) return bs;
			}
		}

		searchPos = bs + 1;
	}

	return -1;
}

string ProtectMarkup(string text, array<string> &inout protectedTokens, array<string> &inout protectedParts, bool &out protectionOverflow)
{
	protectionOverflow = false;
	if (!ProtectSubtitleMarkup) return text;

	string ret = "";
	int pos = 0;
	int len = text.length();
	int tokenCursor = 0;
	bool hasAssOverride = text.find("{\\") >= 0;
	int htmlStart = -2;
	int assStart = -2;
	int assEscStart = -2;

	while (pos < len)
	{
		if (htmlStart != -1 && htmlStart < pos) htmlStart = text.find("<", pos);
		if (assStart != -1 && assStart < pos) assStart = text.find("{\\", pos);
		if (assEscStart != -1 && assEscStart < pos) assEscStart = FindAssEscapeStart(text, pos, hasAssOverride);
		int start = -1;
		int kind = 0;

		if (htmlStart >= 0)
		{
			start = htmlStart;
			kind = 1;
		}
		if (assStart >= 0 && (start < 0 || assStart < start))
		{
			start = assStart;
			kind = 2;
		}
		if (assEscStart >= 0 && (start < 0 || assEscStart < start))
		{
			start = assEscStart;
			kind = 3;
		}

		if (start < 0)
		{
			ret += text.substr(pos);
			break;
		}

		int end = -1;
		if (kind == 1) end = FindHtmlTagEnd(text, start);
		else if (kind == 2) end = FindAssTagEnd(text, start);
		else end = start + 1;

		if (end < 0)
		{
			int skipLen = (kind == 2) ? 2 : 1;
			ret += text.substr(pos, start - pos + skipLen);
			pos = start + skipLen;
			continue;
		}

		while (tokenCursor < ProtectionTokens.size() && text.find(ProtectionTokens[tokenCursor]) >= 0)
		{
			tokenCursor++;
		}

		if (tokenCursor >= ProtectionTokens.size())
		{
			protectionOverflow = true;
			while (protectedTokens.size() > 0) protectedTokens.removeAt(protectedTokens.size() - 1);
			while (protectedParts.size() > 0) protectedParts.removeAt(protectedParts.size() - 1);
			return "";
		}

		ret += text.substr(pos, start - pos);
		string token = ProtectionTokens[tokenCursor];
		tokenCursor++;
		protectedTokens.insertLast(token);
		protectedParts.insertLast(text.substr(start, end - start + 1));
		ret += token;
		pos = end + 1;
	}

	return ret;
}

string RestoreMarkup(string text, array<string> &in protectedTokens, array<string> &in protectedParts)
{
	if (!ProtectSubtitleMarkup) return text;

	for (int i = 0, len = protectedParts.size(); i < len; i++)
	{
		text.replace(protectedTokens[i], protectedParts[i]);
	}

	return text;
}

bool MissingProtectedToken(string text, array<string> &in protectedTokens)
{
	if (!ProtectSubtitleMarkup) return false;

	for (int i = 0, len = protectedTokens.size(); i < len; i++)
	{
		if (text.find(protectedTokens[i]) < 0) return true;
	}

	return false;
}

bool HasInvalidProtectedTokens(string text, array<string> &in protectedTokens, array<string> &in protectedParts)
{
	if (!ProtectSubtitleMarkup) return false;

	int textLen = text.length();
	int tokCount = protectedTokens.size();
	array<int> tokenPositions;
	for (int i = 0; i < tokCount; i++)
	{
		string token = protectedTokens[i];
		int firstPos = text.find(token, 0);
		if (firstPos < 0) return true;
		int nextSearch = firstPos + token.length();
		if (nextSearch < textLen && text.find(token, nextSearch) >= 0) return true;
		tokenPositions.insertLast(firstPos);
	}

	array<string> openTagNames;
	array<int> openTagIndices;
	array<string> tagBaseNames;
	array<int> tagIsClose;
	array<int> tagPaired;
	array<int> tagOrder;
	int partCount = protectedParts.size();
	for (int i = 0; i < partCount && i < tokCount; i++)
	{
		string part = protectedParts[i];
		int pLen = part.length();
		if (pLen < 3 || part.substr(0, 1) != "<" || part.substr(pLen - 1, 1) != ">")
		{
			tagBaseNames.insertLast("");
			tagIsClose.insertLast(0);
			tagPaired.insertLast(0);
			continue;
		}
		if (part.substr(pLen - 2, 2) == "/>")
		{
			tagBaseNames.insertLast("");
			tagIsClose.insertLast(0);
			tagPaired.insertLast(0);
			continue;
		}

		bool isClosing = part.substr(1, 1) == "/";
		int nameStart = isClosing ? 2 : 1;
		int idx = nameStart;
		while (idx < pLen && IsHtmlTagNameChar(part.substr(idx, 1))) idx++;
		if (idx <= nameStart)
		{
			tagBaseNames.insertLast("");
			tagIsClose.insertLast(0);
			tagPaired.insertLast(0);
			continue;
		}

		string rawName = part.substr(nameStart, idx - nameStart);
		int dotIdx = rawName.find(".");
		string baseName = ToAsciiLower(dotIdx >= 0 ? rawName.substr(0, dotIdx) : rawName);
		if (baseName == "br" || baseName == "hr")
		{
			tagBaseNames.insertLast("");
			tagIsClose.insertLast(0);
			tagPaired.insertLast(0);
			continue;
		}

		tagBaseNames.insertLast(baseName);
		tagIsClose.insertLast(isClosing ? 1 : 0);
		tagPaired.insertLast(0);
		tagOrder.insertLast(i);

		if (!isClosing)
		{
			openTagNames.insertLast(baseName);
			openTagIndices.insertLast(i);
		}
		else
		{
			for (int k = openTagNames.size() - 1; k >= 0; k--)
			{
				if (openTagNames[k] == baseName)
				{
					int openIdx = openTagIndices[k];
					if (tokenPositions[openIdx] >= tokenPositions[i]) return true;
					tagPaired[i] = 1;
					openTagNames.removeAt(k);
					openTagIndices.removeAt(k);
					break;
				}
			}
		}
	}

	int orderCount = tagOrder.size();

	// Only enforce strict LIFO nesting on output when the original source tags were LIFO-valid;
	// pre-existing misnested source subtitles (e.g. <b><i>Hello</b></i>) should not be rejected
	// when the model preserves every tag in valid open-before-close order.
	bool origLifoValid = true;
	array<string> origStack;
	for (int i = 0; i < orderCount; i++)
	{
		int idx = tagOrder[i];
		string baseName = tagBaseNames[idx];
		if (tagIsClose[idx] == 0)
		{
			origStack.insertLast(baseName);
		}
		else if (tagPaired[idx] == 1)
		{
			int sSize = origStack.size();
			if (sSize == 0 || origStack[sSize - 1] != baseName)
			{
				origLifoValid = false;
				break;
			}
			origStack.removeAt(sSize - 1);
		}
	}

	if (!origLifoValid) return false;

	for (int i = 1; i < orderCount; i++)
	{
		int keyIdx = tagOrder[i];
		int keyPos = tokenPositions[keyIdx];
		int j = i - 1;
		while (j >= 0 && tokenPositions[tagOrder[j]] > keyPos)
		{
			tagOrder[j + 1] = tagOrder[j];
			j--;
		}
		tagOrder[j + 1] = keyIdx;
	}

	array<string> activeStack;
	for (int i = 0; i < orderCount; i++)
	{
		int idx = tagOrder[i];
		string baseName = tagBaseNames[idx];
		if (tagIsClose[idx] == 0)
		{
			activeStack.insertLast(baseName);
		}
		else if (tagPaired[idx] == 1)
		{
			int sSize = activeStack.size();
			if (sSize == 0 || activeStack[sSize - 1] != baseName) return true;
			activeStack.removeAt(sSize - 1);
		}
	}

	return false;
}

bool IsProtectedToken(string token, array<string> &in protectedTokens)
{
	for (int i = 0, len = protectedTokens.size(); i < len; i++)
	{
		if (protectedTokens[i] == token) return true;
	}
	return false;
}

bool HasUnexpectedProtectedToken(string text, string originalText, array<string> &in protectedTokens)
{
	if (!ProtectSubtitleMarkup) return false;

	string lowerText = ToAsciiLower(text);
	string lowerOrig = ToAsciiLower(originalText);
	int scanPos = 0;
	int lowerLen = lowerText.length();

	while (scanPos < lowerLen)
	{
		int found = lowerText.find("__pot_tag_", scanPos);
		if (found < 0) break;

		int endIdx = found + 10;
		while (endIdx < lowerLen && IsAsciiAlphaNum(lowerText.substr(endIdx, 1))) endIdx++;

		if (endIdx > found + 10 && endIdx + 2 <= lowerLen && lowerText.substr(endIdx, 2) == "__")
		{
			int tokLen = endIdx + 2 - found;
			string rawCandidate = text.substr(found, tokLen);
			string lowerCandidate = lowerText.substr(found, tokLen);

			if (!IsProtectedToken(rawCandidate, protectedTokens) && lowerOrig.find(lowerCandidate) < 0)
			{
				return true;
			}
			scanPos = endIdx + 2;
		}
		else
		{
			scanPos = found + 9;
		}
	}

	return false;
}

bool HasTranslatableText(string requestText, array<string> &in protectedTokens)
{
	string probe = requestText;
	for (int i = 0, len = protectedTokens.size(); i < len; i++)
	{
		probe.replace(protectedTokens[i], "");
	}
	probe = TrimWhitespace(probe);
	return !probe.empty();
}

string ServerLogin(string User, string Pass)
{
	http_url = "";
	http_url_normalized = false;
	runtime_model = "";
	api_key = "";
	last_error = "";
	ClearCache();

	string normalizedUrl = NormalizeBaseUrl(User);
	if (normalizedUrl.empty())
	{
		SetLastError("Server URL is invalid. Use an http:// or https:// URL without credentials, query strings, or fragments.");
		return "fail";
	}

	string parsedModel = "";
	string parsedKey = "";
	string options = Pass;
	options = TrimWhitespace(options);
	if (!options.empty())
	{
		bool hasModel = HasOption(options, "model");
		bool hasKey = HasOption(options, "key") || HasOption(options, "apiKey") || HasOption(options, "api_key");

		string rawKey = "";
		if (!hasModel && !hasKey)
		{
			rawKey = options;
		}
		else
		{
			string model = GetOptionValue(options, "model");
			string key = GetOptionValue(options, "key");
			if (key.empty()) key = GetOptionValue(options, "apiKey");
			if (key.empty()) key = GetOptionValue(options, "api_key");

			if (!model.empty()) parsedModel = SanitizeModelName(model);
			rawKey = key;
		}

		if (!rawKey.empty())
		{
			string safeKey = SanitizeApiKey(rawKey);
			if (safeKey.empty())
			{
				SetLastError("API key is invalid. Re-enter a valid key without spaces or control characters.");
				return "fail";
			}
			parsedKey = safeKey;
		}
	}

	http_url = normalizedUrl;
	http_url_normalized = true;
	runtime_model = parsedModel;
	api_key = parsedKey;
	return "200 ok";
}

void ServerLogout()
{
	http_url = "";
	http_url_normalized = false;
	runtime_model = "";
	api_key = "";
	last_error = "";
	ClearCache();
}

void OnFinalize()
{
	ServerLogout();
}

array<string> GetSrcLangs()
{
	array<string> ret = LangTable;
	
	return ret;
}

array<string> GetDstLangs()
{
	array<string> ret = LangTable;
	
	ret.erase(0);
	return ret;
}

bool IsNonVisibleContentPartType(string typeStr)
{
	string partType = ToAsciiLower(typeStr);
	partType = TrimWhitespace(partType);
	if (partType == "refusal" || partType == "summary" || partType == "summary_text" || partType == "redacted_thinking") return true;
	if (partType.find("thinking") >= 0 || partType.find("reasoning") >= 0 || partType.find("thought") >= 0) return true;
	return false;
}

string ExtractContentPart(JsonValue part, int depth)
{
	if (depth > 4) return "";
	if (part.isString()) return part.asString();

	if (part.isArray())
	{
		string joined = "";
		for (int i = 0, len = part.size(); i < len; i++)
		{
			joined += ExtractContentPart(part[i], depth + 1);
		}
		return joined;
	}

	if (part.isObject())
	{
		JsonValue typeNode = part["type"];
		if (typeNode.isString() && IsNonVisibleContentPartType(typeNode.asString()))
		{
			return "";
		}

		JsonValue textNode = part["text"];
		if (textNode.isString())
		{
			string textVal = textNode.asString();
			if (!textVal.empty()) return textVal;
		}
		else if (textNode.isObject())
		{
			JsonValue valNode = textNode["value"];
			if (valNode.isString())
			{
				string valStr = valNode.asString();
				if (!valStr.empty()) return valStr;
			}
		}

		return ExtractContentPart(part["content"], depth + 1);
	}

	return "";
}

string ExtractContentValue(JsonValue content)
{
	return ExtractContentPart(content, 0);
}

string findContentDepth(JsonValue node, int depth, int &inout visitedNodes)
{
	if (depth > 32 || visitedNodes >= 2000) return "";
	visitedNodes++;

	if (node.isObject())
	{
		JsonValue typeNode = node["type"];
		if (typeNode.isString() && IsNonVisibleContentPartType(typeNode.asString()))
		{
			return "";
		}

		string extracted = ExtractContentValue(node["content"]);
		if (!extracted.empty()) return extracted;

		array<string> keys = node.getKeys();
		for (int i = 0, len = keys.size(); i < len; i++)
		{
			if (visitedNodes >= 2000) return "";
			string k = keys[i];
			string kLower = ToAsciiLower(k);
			if (kLower == "error" || kLower == "reasoning" || kLower == "reasoning_content" || kLower == "reasoning_details" || kLower == "thinking" || kLower == "thought" || kLower == "thoughts" || kLower == "refusal" || kLower == "summary" || kLower == "summary_text" || kLower == "redacted_thinking" || kLower.find("thinking") >= 0 || kLower.find("reasoning") >= 0 || kLower.find("thought") >= 0)
			{
				continue;
			}

			string ret = findContentDepth(node[k], depth + 1, visitedNodes);
			if (!ret.empty()) return ret;
		}
	}
	else if (node.isArray())
	{
		for (int i = 0, len = node.size(); i < len; i++)
		{
			if (visitedNodes >= 2000) return "";
			string ret = findContentDepth(node[i], depth + 1, visitedNodes);
			if (!ret.empty()) return ret;
		}
	}
	return "";
}

string findContent(JsonValue node)
{
	int visited = 0;
	return findContentDepth(node, 0, visited);
}

string EscapeJson(string text)
{
	text.replace("\\", "\\\\");
	text.replace("\"", "\\\"");
	string nul = "\x00";
	if (nul.length() == 1) text.replace(nul, "\\u0000");
	text.replace("\x01", "\\u0001");
	text.replace("\x02", "\\u0002");
	text.replace("\x03", "\\u0003");
	text.replace("\x04", "\\u0004");
	text.replace("\x05", "\\u0005");
	text.replace("\x06", "\\u0006");
	text.replace("\x07", "\\u0007");
	text.replace("\x08", "\\b");
	text.replace("\t", "\\t");
	text.replace("\n", "\\n");
	text.replace("\x0B", "\\u000b");
	text.replace("\x0C", "\\f");
	text.replace("\r", "\\r");
	text.replace("\x0E", "\\u000e");
	text.replace("\x0F", "\\u000f");
	text.replace("\x10", "\\u0010");
	text.replace("\x11", "\\u0011");
	text.replace("\x12", "\\u0012");
	text.replace("\x13", "\\u0013");
	text.replace("\x14", "\\u0014");
	text.replace("\x15", "\\u0015");
	text.replace("\x16", "\\u0016");
	text.replace("\x17", "\\u0017");
	text.replace("\x18", "\\u0018");
	text.replace("\x19", "\\u0019");
	text.replace("\x1A", "\\u001a");
	text.replace("\x1B", "\\u001b");
	text.replace("\x1C", "\\u001c");
	text.replace("\x1D", "\\u001d");
	text.replace("\x1E", "\\u001e");
	text.replace("\x1F", "\\u001f");
	return text;
}

string DecodeCommonUrlEscapes(string text)
{
	text.replace("%09", "\t");
	text.replace("%0A", "\n");
	text.replace("%0a", "\n");
	text.replace("%0D", "\r");
	text.replace("%0d", "\r");
	text.replace("%20", " ");
	text.replace("%21", "!");
	text.replace("%22", "\"");
	text.replace("%23", "#");
	text.replace("%24", "$");
	text.replace("%26", "&");
	text.replace("%27", "'");
	text.replace("%28", "(");
	text.replace("%29", ")");
	text.replace("%2A", "*");
	text.replace("%2a", "*");
	text.replace("%2B", "+");
	text.replace("%2b", "+");
	text.replace("%2C", ",");
	text.replace("%2c", ",");
	text.replace("%2D", "-");
	text.replace("%2d", "-");
	text.replace("%2E", ".");
	text.replace("%2e", ".");
	text.replace("%2F", "/");
	text.replace("%2f", "/");
	text.replace("%3A", ":");
	text.replace("%3a", ":");
	text.replace("%3B", ";");
	text.replace("%3b", ";");
	text.replace("%3D", "=");
	text.replace("%3d", "=");
	text.replace("%3F", "?");
	text.replace("%3f", "?");
	text.replace("%40", "@");
	text.replace("%5B", "[");
	text.replace("%5b", "[");
	text.replace("%5C", "\\");
	text.replace("%5c", "\\");
	text.replace("%5D", "]");
	text.replace("%5d", "]");
	text.replace("%7B", "{");
	text.replace("%7b", "{");
	text.replace("%7D", "}");
	text.replace("%7d", "}");
	text.replace("%3C", "<");
	text.replace("%3c", "<");
	text.replace("%3E", ">");
	text.replace("%3e", ">");
	text.replace("%5E", "^");
	text.replace("%5e", "^");
	text.replace("%5F", "_");
	text.replace("%5f", "_");
	text.replace("%60", "`");
	text.replace("%7C", "|");
	text.replace("%7c", "|");
	text.replace("%7E", "~");
	text.replace("%7e", "~");
	// Decode literal percent last so double-encoded tokens like %2520 are not decoded twice.
	text.replace("%25", "%");
	return text;
}

string NormalizeBaseUrl(string url)
{
	url = TrimWhitespace(url);
	if (url.empty())
	{
		url = DefaultBaseUrl;
		url = TrimWhitespace(url);
	}
	if (url.empty() || url.length() > 2048 || ContainsControlOrWhitespace(url)) return "";
	if (url.find("\\") >= 0 || url.find("?") >= 0 || url.find("#") >= 0) return "";

	string schemePrefix = "";
	int prefixLen = 0;
	if (url.length() > 8)
	{
		string p8 = ToAsciiLower(url.substr(0, 8));
		if (p8 == "https://")
		{
			schemePrefix = "https://";
			prefixLen = 8;
		}
	}
	if (prefixLen == 0 && url.length() > 7)
	{
		string p7 = ToAsciiLower(url.substr(0, 7));
		if (p7 == "http://")
		{
			schemePrefix = "http://";
			prefixLen = 7;
		}
	}
	if (prefixLen == 0) return "";

	int slashIdx = url.find("/", prefixLen);
	string authority = slashIdx < 0 ? url.substr(prefixLen) : url.substr(prefixLen, slashIdx - prefixLen);
	string path = slashIdx < 0 ? "" : url.substr(slashIdx);

	if (authority.empty() || authority.find("@") >= 0) return "";

	string normalizedAuthority = "";
	if (authority.substr(0, 1) == "[")
	{
		int closeBracket = authority.find("]", 1);
		if (closeBracket < 0) return "";
		string ipv6Host = ToAsciiLower(authority.substr(1, closeBracket - 1));
		if (!IsValidIPv6Literal(ipv6Host)) return "";

		string rest = authority.substr(closeBracket + 1);
		string portPart = "";
		if (!rest.empty())
		{
			if (rest.substr(0, 1) != ":") return "";
			portPart = rest.substr(1);
			if (portPart.find(":") >= 0) return "";
			int port = 0;
			if (!TryParseStrictPositiveInt(portPart, port) || port < 1 || port > 65535) return "";
		}
		normalizedAuthority = "[" + ipv6Host + "]" + (portPart.empty() ? "" : ":" + portPart);
	}
	else
	{
		if (authority.find("[") >= 0 || authority.find("]") >= 0) return "";
		int colonIdx = authority.find(":");
		string host = colonIdx < 0 ? authority : authority.substr(0, colonIdx);
		string portPart = colonIdx < 0 ? "" : authority.substr(colonIdx + 1);
		if (colonIdx >= 0)
		{
			if (portPart.find(":") >= 0) return "";
			int port = 0;
			if (!TryParseStrictPositiveInt(portPart, port) || port < 1 || port > 65535) return "";
		}

		host = ToAsciiLower(host);
		if (!IsValidIPv4(host))
		{
			if (IsNumericOrHexIpv4LikeHost(host)) return "";
			if (!IsValidHostname(host)) return "";
		}
		normalizedAuthority = host + (portPart.empty() ? "" : ":" + portPart);
	}

	if (!IsValidUrlPath(path)) return "";
	if (path.find("//") >= 0) return "";

	while (path.length() > 1 && path.substr(path.length() - 1, 1) == "/")
	{
		path = path.substr(0, path.length() - 1);
	}

	if (path == "/.." || path.find("/../") >= 0 || (path.length() >= 3 && path.substr(path.length() - 3) == "/..")) return "";
	if (path == "/." || path.find("/./") >= 0 || (path.length() >= 2 && path.substr(path.length() - 2) == "/.")) return "";

	string pathLower = ToAsciiLower(path);
	if (pathLower.length() >= 20 && pathLower.substr(pathLower.length() - 20) == "/v1/chat/completions")
	{
		path = path.substr(0, path.length() - 20);
	}
	else if (pathLower.length() >= 3 && pathLower.substr(pathLower.length() - 3) == "/v1")
	{
		path = path.substr(0, path.length() - 3);
	}

	string normalized = (path.empty() || path == "/") ? (schemePrefix + normalizedAuthority + "/") : (schemePrefix + normalizedAuthority + path + "/");
	if (normalized.length() > 2048) return "";
	return normalized;
}

string BuildSendHeader()
{
	string headers = "";
	if (!AppendSanitizedHeader(headers, "Content-Type", "application/json")) return "";
	if (!AppendSanitizedHeader(headers, "accept", "application/json")) return "";
	if (!api_key.empty())
	{
		string safeKey = SanitizeApiKey(api_key);
		if (safeKey.empty()) return "";
		if (!AppendSanitizedHeader(headers, "Authorization", "Bearer " + safeKey)) return "";
	}
	return headers;
}

string getChoiceDeltaContent(JsonValue root)
{
	if (root.isObject())
	{
		JsonValue choices = root["choices"];
		if (choices.isArray())
		{
			for (int i = 0, len = choices.size(); i < len; i++)
			{
				JsonValue choice = choices[i];
				if (!choice.isObject()) continue;

				JsonValue delta = choice["delta"];
				if (delta.isObject())
				{
					string deltaContent = ExtractContentValue(delta["content"]);
					if (!deltaContent.empty()) return deltaContent;
				}
			}
		}
	}

	return "";
}

string getChoiceMessageContent(JsonValue root)
{
	if (root.isObject())
	{
		JsonValue choices = root["choices"];
		if (choices.isArray())
		{
			for (int i = 0, len = choices.size(); i < len; i++)
			{
				JsonValue choice = choices[i];
				if (!choice.isObject()) continue;

				JsonValue message = choice["message"];
				if (message.isObject())
				{
					string content = ExtractContentValue(message["content"]);
					if (!content.empty()) return content;
				}

				JsonValue text = choice["text"];
				if (text.isString())
				{
					string textVal = text.asString();
					if (!textVal.empty()) return textVal;
				}
			}
		}
	}

	return "";
}

string getChoiceContent(JsonValue root)
{
	if (root.isObject())
	{
		JsonValue choices = root["choices"];
		if (choices.isArray())
		{
			string msgContent = getChoiceMessageContent(root);
			if (!msgContent.empty()) return msgContent;
			return getChoiceDeltaContent(root);
		}
	}

	return findContent(root);
}

string ExtractNonEmptyJsonString(JsonValue node)
{
	if (!node.isString()) return "";
	string value = node.asString();
	string probe = value;
	probe = TrimWhitespace(probe);
	return probe.empty() ? "" : value;
}

string ExtractErrorDetailMessageBudget(JsonValue detailNode, int depth, int &inout visitedNodes)
{
	if (depth > 8 || visitedNodes >= 2000) return "";
	visitedNodes++;
	string detail = ExtractNonEmptyJsonString(detailNode);
	if (!detail.empty()) return detail;

	if (detailNode.isObject())
	{
		return ExtractErrorObjectMessageBudget(detailNode, depth + 1, visitedNodes);
	}
	if (detailNode.isArray())
	{
		for (int i = 0, len = detailNode.size(); i < len; i++)
		{
			if (visitedNodes >= 2000) return "";
			string itemMsg = ExtractErrorDetailMessageBudget(detailNode[i], depth + 1, visitedNodes);
			if (!itemMsg.empty()) return itemMsg;
		}
	}
	return "";
}

string ExtractErrorDetailMessage(JsonValue detailNode, int depth = 0)
{
	int visited = 0;
	return ExtractErrorDetailMessageBudget(detailNode, depth, visited);
}

string ExtractErrorObjectMessageBudget(JsonValue errNode, int depth, int &inout visitedNodes)
{
	if (depth > 8 || visitedNodes >= 2000) return "";
	visitedNodes++;
	if (errNode.isObject())
	{
		string message = ExtractNonEmptyJsonString(errNode["message"]);
		if (!message.empty()) return message;

		string detail = ExtractErrorDetailMessageBudget(errNode["detail"], depth + 1, visitedNodes);
		if (!detail.empty()) return detail;

		string nestedErr = ExtractErrorDetailMessageBudget(errNode["error"], depth + 1, visitedNodes);
		if (!nestedErr.empty()) return nestedErr;

		string msgStr = ExtractNonEmptyJsonString(errNode["msg"]);
		if (!msgStr.empty()) return msgStr;

		JsonValue metadata = errNode["metadata"];
		if (metadata.isObject())
		{
			string rawMeta = ExtractNonEmptyJsonString(metadata["raw"]);
			if (!rawMeta.empty()) return rawMeta;
		}

		JsonValue codeNode = errNode["code"];
		string codeStr = ExtractNonEmptyJsonString(codeNode);
		if (!codeStr.empty()) return codeStr;
		if (codeNode.isInt()) return formatInt(codeNode.asInt());
		else if (codeNode.isInt64()) return formatInt(codeNode.asInt64());
		else if (codeNode.isUInt64()) return formatUInt(codeNode.asUInt64());

		string typeStr = ExtractNonEmptyJsonString(errNode["type"]);
		if (!typeStr.empty()) return typeStr;

		return "";
	}

	return ExtractNonEmptyJsonString(errNode);
}

string ExtractErrorObjectMessage(JsonValue errNode, int depth = 0)
{
	int visited = 0;
	return ExtractErrorObjectMessageBudget(errNode, depth, visited);
}

string getErrorMessage(JsonValue root, bool allowTopLevelFallback = true)
{
	if (root.isObject())
	{
		int visited = 0;
		string rootErr = ExtractErrorDetailMessageBudget(root["error"], 0, visited);
		if (!rootErr.empty()) return rootErr;

		JsonValue choices = root["choices"];
		if (choices.isArray() && choices.size() > 0)
		{
			for (int i = 0, len = choices.size(); i < len; i++)
			{
				if (visited >= 2000) break;
				JsonValue choice = choices[i];
				if (!choice.isObject())
				{
					visited++;
					continue;
				}
				string choiceErr = ExtractErrorDetailMessageBudget(choice["error"], 0, visited);
				if (!choiceErr.empty()) return choiceErr;
			}
		}

		if (allowTopLevelFallback)
		{
			if (visited < 2000)
			{
				string detailMsg = ExtractErrorDetailMessageBudget(root["detail"], 0, visited);
				if (!detailMsg.empty()) return detailMsg;
			}

			string rootMsg = ExtractNonEmptyJsonString(root["message"]);
			if (!rootMsg.empty()) return rootMsg;

			string rootMsgShort = ExtractNonEmptyJsonString(root["msg"]);
			if (!rootMsgShort.empty()) return rootMsgShort;
		}
	}
	return "";
}

string getFinishReason(JsonValue root)
{
	if (!root.isObject()) return "";
	JsonValue choices = root["choices"];
	if (!choices.isArray()) return "";

	string firstReason = "";
	string lengthReason = "";
	for (int i = 0, len = choices.size(); i < len; i++)
	{
		JsonValue choice = choices[i];
		if (!choice.isObject()) continue;

		JsonValue fr = choice["finish_reason"];
		if (!fr.isString()) continue;

		string reason = ToAsciiLower(fr.asString());
		reason = TrimWhitespace(reason);
		if (reason.empty()) continue;

		if (reason == "error" || reason == "content_filter")
		{
			return reason;
		}
		if (reason == "length" && lengthReason.empty())
		{
			lengthReason = reason;
		}
		if (firstReason.empty()) firstReason = reason;
	}

	if (!lengthReason.empty()) return lengthReason;
	return firstReason;
}

string BuildSystemPrompt(string langPrompt, bool retryMode, bool hasProtectedTokens = false)
{
	string prompt = langPrompt + " You are a professional subtitle translation engine. Translate only the visible subtitle text into the requested target language. Preserve the original meaning, tone, register, speaker personality, emotion, cultural nuance, humor, idioms, and scene context. Prefer natural, fluent target-language phrasing over literal word-for-word translation. Follow the grammar, punctuation, spacing, and writing conventions of the target language. Keep names, terms, numbers, symbols, and pre-existing non-source-language words unchanged when they should remain as-is. Preserve existing subtitle markup and control codes exactly, including HTML tags, font tags, bracketed effects, and ASS/SSA override blocks like {\\an8}; do not translate or rewrite tags and control codes. Preserve line breaks as much as possible. Never output URL-encoded tokens such as %20, %0A, %2C, %3F, or %5C; use normal spaces, punctuation, line breaks, and characters instead. Output only the translated subtitle text. Do not add explanations, comments, language labels, Markdown, wrapper quotes, or extra text. Do not censor the translation.";

	if (hasProtectedTokens)
	{
		prompt += " The source may contain placeholder tokens such as __POT_TAG_A__; copy every placeholder token exactly once without translating, removing, duplicating, or splitting it, keeping opening and closing placeholders paired around their corresponding translated phrase.";
	}

	if (retryMode)
	{
		prompt += hasProtectedTokens
			? " Retry with stricter formatting: return only the corrected translated subtitle text, preserve all placeholders exactly, and remove any explanatory prefix, Markdown, wrapper quote, or URL-encoded token."
			: " Retry with stricter formatting: return only the corrected translated subtitle text, and remove any explanatory prefix, Markdown, wrapper quote, or URL-encoded token.";
	}

	return prompt;
}

string BuildPostBody(string systemPrompt, string userText)
{
	string safeModel = GetEffectiveModel();
	string modelStr = safeModel.empty() ? "" : "\"model\": \"" + EscapeJson(safeModel) + "\",";
	string paramsStr = "";
	paramsStr += AppendOptionalJsonNumber("temperature", RequestTemperature, "0.2", 0.0, 2.0);
	paramsStr += AppendOptionalJsonPositiveInt("max_tokens", RequestMaxTokens, "4096", 1, 1000000);
	paramsStr += AppendOptionalJsonNumber("top_p", RequestTopP, "0.9", 0.0, 1.0, true);
	paramsStr += AppendOptionalJsonNumber("frequency_penalty", RequestFrequencyPenalty, "0", -2.0, 2.0);
	paramsStr += AppendOptionalJsonNumber("presence_penalty", RequestPresencePenalty, "0", -2.0, 2.0);
	paramsStr += "\"stream\": false,";
	return "{" + modelStr + paramsStr + "\"messages\": [{ \"role\": \"system\", \"content\": \"" + EscapeJson(systemPrompt) + "\" },{ \"role\": \"user\", \"content\": \"" + EscapeJson(userText) + "\" }]}";
}

bool HasChoiceObject(JsonValue root)
{
	JsonValue choices = root["choices"];
	if (!choices.isArray()) return false;
	int choiceCount = choices.size();
	for (int i = 0; i < choiceCount; i++)
	{
		if (choices[i].isObject()) return true;
	}
	return false;
}

bool FlushSseEvent(
	string eventType,
	string eventData,
	bool isHttpError,
	int status,
	bool &inout parsedAnyChunk,
	bool &inout sawDone,
	string &inout lastFinishReason,
	string &inout assembled,
	string &out fatalErr)
{
	fatalErr = "";
	string payload = eventData;
	payload = TrimWhitespace(payload);
	if (payload.empty()) return false;
	if (payload == "[DONE]")
	{
		sawDone = true;
		return false;
	}

	JsonReader reader;
	JsonValue chunkRoot;
	if (reader.parse(payload, chunkRoot) && chunkRoot.isObject())
	{
		parsedAnyChunk = true;

		bool hasChunkChoices = HasChoiceObject(chunkRoot);
		string chunkErr = getErrorMessage(chunkRoot, isHttpError || !hasChunkChoices);
		if (!chunkErr.empty())
		{
			fatalErr = RedactSecrets(isHttpError ? ("HTTP " + formatInt(status) + " API error: " + chunkErr) : ("API error: " + chunkErr));
			return true;
		}

		if (eventType == "error")
		{
			fatalErr = RedactSecrets(isHttpError ? ("HTTP " + formatInt(status) + " API error: " + payload) : ("API error: " + payload));
			return true;
		}

		string chunkFinish = getFinishReason(chunkRoot);
		if (!chunkFinish.empty())
		{
			if (chunkFinish == "error" || chunkFinish == "content_filter")
			{
				lastFinishReason = chunkFinish;
			}
			else if (chunkFinish == "length")
			{
				if (lastFinishReason != "error" && lastFinishReason != "content_filter") lastFinishReason = chunkFinish;
			}
			else if (lastFinishReason.empty())
			{
				lastFinishReason = chunkFinish;
			}
		}

		string deltaText = getChoiceDeltaContent(chunkRoot);
		if (!deltaText.empty())
		{
			assembled += deltaText;
		}
		else
		{
			string msgText = getChoiceMessageContent(chunkRoot);
			if (!msgText.empty()) assembled = msgText;
		}
		return false;
	}

	if (eventType == "error")
	{
		fatalErr = RedactSecrets(isHttpError ? ("HTTP " + formatInt(status) + " API error: " + payload) : ("API error: " + payload));
		return true;
	}

	return false;
}

void UpdateSseJsonTrack(string &in piece, bool isFirstLine, int &inout braceDepth, bool &inout inString, bool &inout seenOpenBrace, bool &inout invalidPrefix, bool &inout isDone)
{
	if (isFirstLine)
	{
		braceDepth = 0;
		inString = false;
		seenOpenBrace = false;
		invalidPrefix = false;
		isDone = false;
	}
	else
	{
		if (inString)
		{
			invalidPrefix = true;
			return;
		}
	}

	if (invalidPrefix) return;

	if (!seenOpenBrace)
	{
		string trimmedPiece = TrimWhitespace(piece);
		if (trimmedPiece.empty()) return;
		if (isDone)
		{
			isDone = false;
			invalidPrefix = true;
			return;
		}
		if (trimmedPiece == "[DONE]")
		{
			isDone = true;
			return;
		}
	}

	int pLen = piece.length();
	int i = 0;
	int qPos = -2;
	int bsPos = -2;
	int oPos = -2;
	int cPos = -2;
	while (i < pLen)
	{
		if (!seenOpenBrace)
		{
			string ch = piece.substr(i, 1);
			if (ch == " " || ch == "\t" || ch == "\r" || ch == "\n")
			{
				i++;
				continue;
			}
			if (ch == "{")
			{
				seenOpenBrace = true;
				braceDepth = 1;
				i++;
				continue;
			}
			invalidPrefix = true;
			return;
		}
		if (inString)
		{
			if (qPos != -1 && qPos < i) qPos = piece.find("\"", i);
			if (bsPos != -1 && bsPos < i) bsPos = piece.find("\\", i);
			if (qPos < 0 && bsPos < 0) return;
			if (bsPos >= 0 && (qPos < 0 || bsPos < qPos))
			{
				if (bsPos + 1 < pLen) i = bsPos + 2;
				else return;
			}
			else
			{
				inString = false;
				i = qPos + 1;
			}
			continue;
		}
		if (braceDepth > 0)
		{
			if (qPos != -1 && qPos < i) qPos = piece.find("\"", i);
			if (oPos != -1 && oPos < i) oPos = piece.find("{", i);
			if (cPos != -1 && cPos < i) cPos = piece.find("}", i);
			int nextPos = -1;
			int kind = 0;
			if (qPos >= 0)
			{
				nextPos = qPos;
				kind = 1;
			}
			if (oPos >= 0 && (nextPos < 0 || oPos < nextPos))
			{
				nextPos = oPos;
				kind = 2;
			}
			if (cPos >= 0 && (nextPos < 0 || cPos < nextPos))
			{
				nextPos = cPos;
				kind = 3;
			}
			if (nextPos < 0) return;
			if (kind == 1) inString = true;
			else if (kind == 2) braceDepth++;
			else braceDepth--;
			i = nextPos + 1;
			continue;
		}
		string ch = piece.substr(i, 1);
		if (ch != " " && ch != "\t" && ch != "\r" && ch != "\n")
		{
			invalidPrefix = true;
			return;
		}
		i++;
	}
}

bool TryParseSseResponse(string body, bool isHttpError, int status, string &out content, string &out errOut)
{
	content = "";
	errOut = "";

	if (body.length() >= 3 && body.substr(0, 3) == "\xEF\xBB\xBF")
	{
		body = body.substr(3);
	}
	body.replace("\r\n", "\n");
	body.replace("\r", "\n");

	string assembled = "";
	string lastFinishReason = "";
	bool parsedAnyChunk = false;
	bool sawDone = false;
	string eventType = "";
	string eventData = "";
	bool hasEventData = false;
	int jsonBraceDepth = 0;
	bool jsonInString = false;
	bool jsonSeenOpenBrace = false;
	bool jsonInvalidPrefix = false;
	bool sseIsDone = false;
	string fatalErr = "";
	JsonReader reader;

	int pos = 0;
	int len = body.length();
	while (pos < len)
	{
		int nl = body.find("\n", pos);
		string line = nl < 0 ? body.substr(pos) : body.substr(pos, nl - pos);
		pos = nl < 0 ? len : nl + 1;

		if (line.empty())
		{
			if (hasEventData)
			{
				if (FlushSseEvent(eventType, eventData, isHttpError, status, parsedAnyChunk, sawDone, lastFinishReason, assembled, fatalErr))
				{
					errOut = fatalErr;
					return true;
				}
				eventData = "";
				hasEventData = false;
				jsonBraceDepth = 0;
				jsonInString = false;
				jsonSeenOpenBrace = false;
				jsonInvalidPrefix = false;
				sseIsDone = false;
			}
			eventType = "";
			continue;
		}

		if (line.substr(0, 1) == ":") continue;

		if (line.length() >= 6 && ToAsciiLower(line.substr(0, 6)) == "event:")
		{
			if (hasEventData && !jsonInvalidPrefix && (sseIsDone || (jsonSeenOpenBrace && jsonBraceDepth == 0 && !jsonInString)))
			{
				string pending = TrimWhitespace(eventData);
				JsonValue probeRoot;
				if (sseIsDone || (reader.parse(pending, probeRoot) && probeRoot.isObject()))
				{
					if (FlushSseEvent(eventType, eventData, isHttpError, status, parsedAnyChunk, sawDone, lastFinishReason, assembled, fatalErr))
					{
						errOut = fatalErr;
						return true;
					}
					eventData = "";
					hasEventData = false;
					jsonBraceDepth = 0;
					jsonInString = false;
					jsonSeenOpenBrace = false;
					jsonInvalidPrefix = false;
					sseIsDone = false;
				}
				else
				{
					jsonInvalidPrefix = true;
				}
			}

			string ev = line.substr(6);
			if (ev.length() > 0 && ev.substr(0, 1) == " ") ev = ev.substr(1);
			ev = TrimWhitespace(ev);
			eventType = ToAsciiLower(ev);
			continue;
		}

		if (line.length() >= 5 && ToAsciiLower(line.substr(0, 5)) == "data:")
		{
			string piece = line.substr(5);
			if (piece.length() > 0 && piece.substr(0, 1) == " ") piece = piece.substr(1);

			if (hasEventData && !jsonInvalidPrefix && (sseIsDone || (jsonSeenOpenBrace && jsonBraceDepth == 0 && !jsonInString)))
			{
				string pending = TrimWhitespace(eventData);
				JsonValue probeRoot;
				if (sseIsDone || (reader.parse(pending, probeRoot) && probeRoot.isObject()))
				{
					if (FlushSseEvent(eventType, eventData, isHttpError, status, parsedAnyChunk, sawDone, lastFinishReason, assembled, fatalErr))
					{
						errOut = fatalErr;
						return true;
					}
					eventData = "";
					hasEventData = false;
					eventType = "";
					jsonBraceDepth = 0;
					jsonInString = false;
					jsonSeenOpenBrace = false;
					jsonInvalidPrefix = false;
					sseIsDone = false;
				}
				else
				{
					jsonInvalidPrefix = true;
				}
			}

			bool firstLine = !hasEventData;
			if (hasEventData) eventData += "\n" + piece;
			else
			{
				eventData = piece;
				hasEventData = true;
			}
			UpdateSseJsonTrack(piece, firstLine, jsonBraceDepth, jsonInString, jsonSeenOpenBrace, jsonInvalidPrefix, sseIsDone);
		}
	}

	if (hasEventData)
	{
		if (FlushSseEvent(eventType, eventData, isHttpError, status, parsedAnyChunk, sawDone, lastFinishReason, assembled, fatalErr))
		{
			errOut = fatalErr;
			return true;
		}
	}

	if (!parsedAnyChunk && !sawDone) return false;

	if (isHttpError)
	{
		errOut = "HTTP error " + formatInt(status) + ".";
		return true;
	}

	if (lastFinishReason == "error" || lastFinishReason == "content_filter")
	{
		errOut = "Server stopped the response: " + lastFinishReason;
		return true;
	}
	if (lastFinishReason == "length")
	{
		errOut = "Translation was truncated. Increase RequestMaxTokens.";
		return true;
	}

	content = assembled;
	if (content.empty()) errOut = "No translation content in response.";
	return true;
}

string SendTranslationRequest(string baseUrl, string SendHeader, string systemPrompt, string userText)
{
	last_error = "";

	if (baseUrl.empty() || baseUrl.length() > 2048 || baseUrl.substr(baseUrl.length() - 1, 1) != "/" || ContainsControlOrWhitespace(baseUrl) || baseUrl.find("\\") >= 0 || baseUrl.find("?") >= 0 || baseUrl.find("#") >= 0)
	{
		SetLastError("Server URL is invalid. Use an http:// or https:// URL without credentials, query strings, or fragments.");
		return "";
	}
	int schemeLen = 0;
	if (baseUrl.length() > 8 && baseUrl.substr(0, 8) == "https://") schemeLen = 8;
	else if (baseUrl.length() > 7 && baseUrl.substr(0, 7) == "http://") schemeLen = 7;
	int authSlash = schemeLen > 0 ? baseUrl.find("/", schemeLen) : -1;
	if (schemeLen == 0 || authSlash <= schemeLen || baseUrl.substr(schemeLen, authSlash - schemeLen).find("@") >= 0)
	{
		SetLastError("Server URL is invalid. Use an http:// or https:// URL without credentials, query strings, or fragments.");
		return "";
	}
	string afterScheme = baseUrl.substr(schemeLen);
	if (afterScheme.find("//") >= 0 || afterScheme.find("/../") >= 0 || afterScheme.find("/./") >= 0 ||
		(afterScheme.length() >= 3 && afterScheme.Right(3) == "/..") ||
		(afterScheme.length() >= 2 && afterScheme.Right(2) == "/."))
	{
		SetLastError("Server URL is invalid. Use an http:// or https:// URL without credentials, query strings, or fragments.");
		return "";
	}

	if (SendHeader.empty())
	{
		SetLastError("API key is invalid. Re-enter a valid key without spaces or control characters.");
		return "";
	}

	if (EnableRequestTimeout) HostIncTimeOut(GetEffectiveRequestTimeoutMs());

	string endpoint = baseUrl + "v1/chat/completions";
	string Post = BuildPostBody(systemPrompt, userText);
	uintptr http = HostOpenHTTP(endpoint, GetEffectiveUserAgent(), SendHeader, Post, true);
	if (http == 0)
	{
		SetLastError("HTTP request failed: " + endpoint);
		return "";
	}

	string json = HostGetContentHTTP(http);
	int status = HostGetStatusHTTP(http);
	HostCloseHTTP(http);

	if (json.length() > 1048576)
	{
		SetLastError("Server response exceeded maximum allowed size.");
		return "";
	}

	if (json.length() >= 3 && json.substr(0, 3) == "\xEF\xBB\xBF")
	{
		json = json.substr(3);
	}

	JsonReader Reader;
	JsonValue Root;
	string ret = "";
	bool parsedObj = Reader.parse(json, Root) && Root.isObject();
	bool isHttpError = (status > 0 && (status < 200 || status >= 300));

	if (!parsedObj)
	{
		string sseContent = "";
		string sseError = "";
		if (TryParseSseResponse(json, isHttpError, status, sseContent, sseError))
		{
			if (!sseError.empty())
			{
				SetLastError(sseError);
				return "";
			}
			if (sseContent.empty())
			{
				SetLastError("No translation content in response.");
				return "";
			}
			return sseContent;
		}
	}

	if (isHttpError)
	{
		string error = parsedObj ? getErrorMessage(Root) : "";
		if (!error.empty())
		{
			SetLastError("HTTP " + formatInt(status) + " API error: " + error);
		}
		else if (parsedObj)
		{
			SetLastError("HTTP error " + formatInt(status) + ".");
		}
		else
		{
			SetLastError("HTTP error " + formatInt(status) + " (non-JSON response).");
		}
	}
	else if (parsedObj)
	{
		bool hasChoiceText = !TrimWhitespace(getChoiceMessageContent(Root)).empty() || !TrimWhitespace(getChoiceDeltaContent(Root)).empty();
		string error = getErrorMessage(Root, !hasChoiceText);
		if (!error.empty())
		{
			SetLastError("API error: " + error);
		}
		else
		{
			string finishReason = getFinishReason(Root);
			if (finishReason == "error" || finishReason == "content_filter")
			{
				SetLastError("Server stopped the response: " + finishReason);
			}
			else if (finishReason == "length")
			{
				SetLastError("Translation was truncated. Increase RequestMaxTokens.");
			}
			else
			{
				ret = getChoiceContent(Root);
				if (ret.empty()) SetLastError("No translation content in response.");
			}
		}
	}
	else
	{
		string trimmedBody = json;
		trimmedBody = TrimWhitespace(trimmedBody);
		if (trimmedBody.empty())
		{
			if (status <= 0) SetLastError("Empty HTTP response (request timed out or connection failed).");
			else SetLastError("Empty HTTP response (status " + formatInt(status) + ").");
		}
		else
		{
			SetLastError("Could not parse JSON response.");
		}
	}

	return ret;
}

int FindThinkingOpenTag(string lower, string tagPrefix, int startPos, int &out openLen)
{
	openLen = 0;
	int len = lower.length();
	int pLen = tagPrefix.length();
	int pos = startPos;
	while (pos < len)
	{
		int idx = lower.find(tagPrefix, pos);
		if (idx < 0) return -1;
		int after = idx + pLen;
		if (after < len)
		{
			string ch = lower.substr(after, 1);
			if (ch == ">")
			{
				openLen = pLen + 1;
				return idx;
			}
			if (ch == " " || ch == "\t" || ch == "\r" || ch == "\n")
			{
				int limit = idx + 256;
				if (limit > len) limit = len;
				for (int j = after + 1; j < limit; j++)
				{
					string c2 = lower.substr(j, 1);
					if (c2 == ">")
					{
						openLen = j - idx + 1;
						return idx;
					}
					if (c2 == "<" || c2 == "\r" || c2 == "\n") break;
				}
			}
		}
		pos = after;
	}
	return -1;
}

string StripThinkingBlocks(string text)
{
	if (text.empty()) return text;

	string lower = ToAsciiLower(text);
	int len = text.length();
	bool hasThinkAttr = (lower.find("<think ") >= 0 || lower.find("<think\t") >= 0 || lower.find("<think\r") >= 0 || lower.find("<think\n") >= 0 ||
		lower.find("<thought ") >= 0 || lower.find("<thought\t") >= 0 || lower.find("<thought\r") >= 0 || lower.find("<thought\n") >= 0);
	int origFirstOpen = -1;
	int dummyLen = 0;
	int origThinkOpen = hasThinkAttr ? FindThinkingOpenTag(lower, "<think", 0, dummyLen) : lower.find("<think>");
	int origThoughtOpen = hasThinkAttr ? FindThinkingOpenTag(lower, "<thought", 0, dummyLen) : lower.find("<thought>");
	if (origThinkOpen >= 0) origFirstOpen = origThinkOpen;
	if (origThoughtOpen >= 0 && (origFirstOpen < 0 || origThoughtOpen < origFirstOpen)) origFirstOpen = origThoughtOpen;
	string outText = "";
	int pos = 0;
	int nextThinkOpen = -2;
	int nextThinkOpenLen = 7;
	int nextThoughtOpen = -2;
	int nextThoughtOpenLen = 9;
	int nextThinkClose = -2;
	int nextThoughtClose = -2;

	while (pos < len)
	{
		if (nextThinkOpen != -1 && nextThinkOpen < pos) nextThinkOpen = hasThinkAttr ? FindThinkingOpenTag(lower, "<think", pos, nextThinkOpenLen) : lower.find("<think>", pos);
		if (nextThoughtOpen != -1 && nextThoughtOpen < pos) nextThoughtOpen = hasThinkAttr ? FindThinkingOpenTag(lower, "<thought", pos, nextThoughtOpenLen) : lower.find("<thought>", pos);

		int openIdx = -1;
		int openLen = 0;
		string openKind = "";

		if (nextThinkOpen >= 0)
		{
			openIdx = nextThinkOpen;
			openLen = nextThinkOpenLen;
			openKind = "t";
		}
		if (nextThoughtOpen >= 0 && (openIdx < 0 || nextThoughtOpen < openIdx))
		{
			openIdx = nextThoughtOpen;
			openLen = nextThoughtOpenLen;
			openKind = "h";
		}

		if (openIdx < 0)
		{
			outText += text.substr(pos);
			break;
		}

		string stack = openKind;
		int scan = openIdx + openLen;
		bool closeMissing = (openKind == "t" ? (nextThinkClose == -1) : (nextThoughtClose == -1));
		if (!closeMissing)
		{
			while (!stack.empty() && scan < len)
			{
				if (nextThinkOpen != -1 && nextThinkOpen < scan) nextThinkOpen = hasThinkAttr ? FindThinkingOpenTag(lower, "<think", scan, nextThinkOpenLen) : lower.find("<think>", scan);
				if (nextThoughtOpen != -1 && nextThoughtOpen < scan) nextThoughtOpen = hasThinkAttr ? FindThinkingOpenTag(lower, "<thought", scan, nextThoughtOpenLen) : lower.find("<thought>", scan);
				if (nextThinkClose != -1 && nextThinkClose < scan) nextThinkClose = lower.find("</think>", scan);
				if (nextThoughtClose != -1 && nextThoughtClose < scan) nextThoughtClose = lower.find("</thought>", scan);

				int evIdx = -1;
				int evKind = 0;
				int evLen = 0;

				if (nextThinkOpen >= 0)
				{
					evIdx = nextThinkOpen;
					evKind = 1;
					evLen = nextThinkOpenLen;
				}
				if (nextThoughtOpen >= 0 && (evIdx < 0 || nextThoughtOpen < evIdx))
				{
					evIdx = nextThoughtOpen;
					evKind = 2;
					evLen = nextThoughtOpenLen;
				}
				if (nextThinkClose >= 0 && (evIdx < 0 || nextThinkClose < evIdx))
				{
					evIdx = nextThinkClose;
					evKind = 3;
					evLen = 8;
				}
				if (nextThoughtClose >= 0 && (evIdx < 0 || nextThoughtClose < evIdx))
				{
					evIdx = nextThoughtClose;
					evKind = 4;
					evLen = 10;
				}

				if (evIdx < 0) break;

				if (evKind == 1)
				{
					stack += "t";
					scan = evIdx + evLen;
				}
				else if (evKind == 2)
				{
					stack += "h";
					scan = evIdx + evLen;
				}
				else
				{
					string expected = (evKind == 3) ? "t" : "h";
					string top = stack.substr(stack.length() - 1, 1);
					if (top != expected) break;
					stack = (stack.length() > 1) ? stack.substr(0, stack.length() - 1) : "";
					scan = evIdx + evLen;
				}
			}
		}

		if (stack.empty())
		{
			if (openIdx > pos) outText += text.substr(pos, openIdx - pos);
			pos = scan;
		}
		else
		{
			outText += text.substr(pos, openIdx + openLen - pos);
			pos = openIdx + openLen;
		}
	}

	string lower2 = ToAsciiLower(outText);
	int len2 = outText.length();
	int scanLimit = (origFirstOpen >= 0 && origFirstOpen <= len2) ? origFirstOpen : len2;
	int lastLeadingCloseEnd = 0;
	int p2 = 0;
	while (p2 < scanLimit)
	{
		int c1 = lower2.find("</think>", p2);
		int c2 = lower2.find("</thought>", p2);
		int cIdx = -1;
		int cLen = 0;
		if (c1 >= 0 && c1 + 8 <= scanLimit)
		{
			cIdx = c1;
			cLen = 8;
		}
		if (c2 >= 0 && c2 + 10 <= scanLimit && (cIdx < 0 || c2 < cIdx))
		{
			cIdx = c2;
			cLen = 10;
		}
		if (cIdx < 0) break;
		lastLeadingCloseEnd = cIdx + cLen;
		p2 = lastLeadingCloseEnd;
	}

	if (lastLeadingCloseEnd > 0)
	{
		outText = lastLeadingCloseEnd < len2 ? outText.substr(lastLeadingCloseEnd) : "";
	}

	return outText;
}

bool ContainsThinkingTag(string text)
{
	if (text.empty()) return false;
	string lower = ToAsciiLower(text);
	int dummyLen = 0;
	return FindThinkingOpenTag(lower, "<think", 0, dummyLen) >= 0 || lower.find("</think>") >= 0 || FindThinkingOpenTag(lower, "<thought", 0, dummyLen) >= 0 || lower.find("</thought>") >= 0;
}

bool HasUnclosedThinkingTag(string raw)
{
	if (raw.empty()) return false;
	return ContainsThinkingTag(StripThinkingBlocks(raw));
}

bool IsWhitespaceChar(string ch)
{
	return ch == " " || ch == "\t" || ch == "\r" || ch == "\n";
}

string StripHttpUrls(string text)
{
	string lower = ToAsciiLower(text);
	string ret = "";
	int pos = 0;
	int len = text.length();

	while (pos < len)
	{
		int httpIdx = lower.find("http://", pos);
		int httpsIdx = lower.find("https://", pos);
		int urlStart = -1;
		if (httpIdx >= 0) urlStart = httpIdx;
		if (httpsIdx >= 0 && (urlStart < 0 || httpsIdx < urlStart)) urlStart = httpsIdx;

		if (urlStart < 0)
		{
			ret += text.substr(pos);
			break;
		}

		ret += text.substr(pos, urlStart - pos);
		int urlEnd = urlStart;
		while (urlEnd < len)
		{
			string ch = text.substr(urlEnd, 1);
			if (IsWhitespaceChar(ch) || ch == ")" || ch == "]" || ch == ">" || ch == "\"" || ch == "'") break;
			urlEnd++;
		}
		ret += " ";
		pos = urlEnd;
	}

	return ret;
}

int CountSubstr(string haystack, string needle)
{
	if (haystack.empty() || needle.empty()) return 0;
	int count = 0;
	int pos = 0;
	int needleLen = needle.length();
	while (pos < haystack.length())
	{
		int idx = haystack.find(needle, pos);
		if (idx < 0) break;
		count++;
		pos = idx + needleLen;
	}
	return count;
}

string MaskProtectionTokensWithSpaces(string text)
{
	string lowerText = ToAsciiLower(text);
	if (lowerText.find("__pot_tag_") < 0) return text;

	string ret = "";
	int pos = 0;
	int len = text.length();
	int lowerLen = lowerText.length();
	while (pos < len)
	{
		int found = lowerText.find("__pot_tag_", pos);
		if (found < 0)
		{
			ret += text.substr(pos);
			break;
		}

		int endIdx = found + 10;
		while (endIdx < lowerLen && IsAsciiAlphaNum(lowerText.substr(endIdx, 1))) endIdx++;

		if (endIdx > found + 10 && endIdx + 2 <= lowerLen && lowerText.substr(endIdx, 2) == "__")
		{
			ret += text.substr(pos, found - pos);
			ret += " ";
			pos = endIdx + 2;
		}
		else
		{
			ret += text.substr(pos, found + 10 - pos);
			pos = found + 10;
		}
	}
	return ret;
}

bool IsUrlEncodedLeftWordOrEscapeNeighbor(string textLower, int pos)
{
	if (pos < 0 || pos >= textLower.length()) return false;
	string ch = textLower.substr(pos, 1);
	if (IsAsciiAlphaNum(ch)) return true;
	if (!IsAsciiByte(ch))
	{
		if (pos >= 2)
		{
			string prev3 = textLower.substr(pos - 2, 3);
			if (prev3 == "–" || prev3 == "—" || prev3 == "‘" || prev3 == "’" || prev3 == "“" || prev3 == "”" ||
				prev3 == "（" || prev3 == "）" || prev3 == "【" || prev3 == "】" || prev3 == "「" || prev3 == "」" ||
				prev3 == "『" || prev3 == "』" || prev3 == "《" || prev3 == "》" || prev3 == "。" || prev3 == "、" ||
				prev3 == "„" || prev3 == "‚" || prev3 == "‹" || prev3 == "›" || prev3 == "−" || prev3 == "≥" ||
				prev3 == "≤" || prev3 == "≈" || prev3 == "€" || prev3 == "…" || prev3 == "•") return false;
		}
		if (pos >= 1)
		{
			string prev2 = textLower.substr(pos - 1, 2);
			if (prev2 == "«" || prev2 == "»" || prev2 == "±" || prev2 == " " ||
				prev2 == "×" || prev2 == "÷" || prev2 == "£" || prev2 == "¥") return false;
		}
		return true;
	}

	return false;
}

bool IsUrlEncodedRightWordChar(string textLower, int pos)
{
	if (pos < 0 || pos >= textLower.length()) return false;
	string ch = textLower.substr(pos, 1);
	string letters = "abcdefghijklmnopqrstuvwxyz";
	if (letters.find(ch) >= 0) return true;
	if (!IsAsciiByte(ch))
	{
		if (pos + 3 <= textLower.length())
		{
			string next3 = textLower.substr(pos, 3);
			if (next3 == "–" || next3 == "—" || next3 == "‘" || next3 == "’" || next3 == "“" || next3 == "”" ||
				next3 == "（" || next3 == "）" || next3 == "【" || next3 == "】" || next3 == "「" || next3 == "」" ||
				next3 == "『" || next3 == "』" || next3 == "《" || next3 == "》" || next3 == "。" || next3 == "、" ||
				next3 == "„" || next3 == "‚" || next3 == "‹" || next3 == "›" || next3 == "−" || next3 == "≥" ||
				next3 == "≤" || next3 == "≈" || next3 == "€" || next3 == "…" || next3 == "•") return false;
		}
		if (pos + 2 <= textLower.length())
		{
			string next2 = textLower.substr(pos, 2);
			if (next2 == "«" || next2 == "»" || next2 == "±" || next2 == " " ||
				next2 == "×" || next2 == "÷" || next2 == "£" || next2 == "¥") return false;
		}
		return true;
	}
	return false;
}

int SkipProtectionTokenBackward(string textLower, int pos)
{
	if (pos < 12) return pos;
	if (textLower.substr(pos - 1, 2) != "__") return pos;
	int cur = pos - 2;
	int alnumCount = 0;
	while (cur >= 0 && IsAsciiAlphaNum(textLower.substr(cur, 1)))
	{
		alnumCount++;
		cur--;
	}
	if (alnumCount > 0 && cur >= 9 && textLower.substr(cur - 9, 10) == "__pot_tag_")
	{
		return cur - 10;
	}
	return pos;
}

int SkipProtectionTokenForward(string textLower, int pos)
{
	int len = textLower.length();
	if (pos < 0 || pos + 13 > len) return pos;
	if (textLower.substr(pos, 10) != "__pot_tag_") return pos;
	int cur = pos + 10;
	int alnumCount = 0;
	while (cur < len && IsAsciiAlphaNum(textLower.substr(cur, 1)))
	{
		alnumCount++;
		cur++;
	}
	if (alnumCount > 0 && cur + 2 <= len && textLower.substr(cur, 2) == "__")
	{
		return cur + 2;
	}
	return pos;
}

int CountBridgedPercent20(string rawLower)
{
	int count = 0;
	int pos = 0;
	int len = rawLower.length();
	string bridgePunct = ".,!?):;]";
	while (pos < len)
	{
		int idx = rawLower.find("%20", pos);
		if (idx < 0) break;
		int rightPos = idx + 3;
		int skippedRight = SkipProtectionTokenForward(rawLower, rightPos);
		while (skippedRight > rightPos)
		{
			rightPos = skippedRight;
			skippedRight = SkipProtectionTokenForward(rawLower, rightPos);
		}
		if (idx > 0 && IsUrlEncodedRightWordChar(rawLower, rightPos))
		{
			int leftPos = idx - 1;
			int skipped = SkipProtectionTokenBackward(rawLower, leftPos);
			while (skipped < leftPos)
			{
				leftPos = skipped;
				skipped = SkipProtectionTokenBackward(rawLower, leftPos);
			}
			if (leftPos < idx - 1 && leftPos >= 0 && IsUrlEncodedLeftWordOrEscapeNeighbor(rawLower, leftPos))
			{
				count++;
			}
			else if (leftPos > 0 && bridgePunct.find(rawLower.substr(leftPos, 1)) >= 0)
			{
				int beforePunct = leftPos - 1;
				int skippedBefore = SkipProtectionTokenBackward(rawLower, beforePunct);
				while (skippedBefore < beforePunct)
				{
					beforePunct = skippedBefore;
					skippedBefore = SkipProtectionTokenBackward(rawLower, beforePunct);
				}
				if (beforePunct >= 0 && IsUrlEncodedLeftWordOrEscapeNeighbor(rawLower, beforePunct))
				{
					count++;
				}
			}
		}
		pos = idx + 3;
	}
	return count;
}

int CountStandalonePercent20(string textLower)
{
	int count = 0;
	int pos = 0;
	int len = textLower.length();
	while (pos < len)
	{
		int idx = textLower.find("%20", pos);
		if (idx < 0) break;
		bool leftAdj = idx > 0 && IsUrlEncodedLeftWordOrEscapeNeighbor(textLower, idx - 1);
		bool followedByDigit = idx + 3 < len && DigitValue(textLower.substr(idx + 3, 1)) >= 0;
		if (leftAdj || !followedByDigit)
		{
			count++;
		}
		pos = idx + 3;
	}
	return count;
}

int CountLeftAdjacentPercent20(string textLower)
{
	int count = 0;
	int pos = 0;
	int len = textLower.length();
	while (pos < len)
	{
		int idx = textLower.find("%20", pos);
		if (idx < 0) break;
		if (idx > 0 && IsUrlEncodedLeftWordOrEscapeNeighbor(textLower, idx - 1))
		{
			if (DigitValue(textLower.substr(idx - 1, 1)) >= 0)
			{
				int rightPos = idx + 3;
				int skippedRight = SkipProtectionTokenForward(textLower, rightPos);
				while (skippedRight > rightPos)
				{
					rightPos = skippedRight;
					skippedRight = SkipProtectionTokenForward(textLower, rightPos);
				}
				if (IsUrlEncodedRightWordChar(textLower, rightPos)) count++;
			}
			else
			{
				count++;
			}
		}
		pos = idx + 3;
	}
	return count;
}

int CountLeftAdjacentEscape(string textLower, string needle)
{
	if (textLower.empty() || needle.empty()) return 0;
	int count = 0;
	int pos = 0;
	int len = textLower.length();
	int needleLen = needle.length();
	while (pos < len)
	{
		int idx = textLower.find(needle, pos);
		if (idx < 0) break;
		if (idx > 0 && IsUrlEncodedLeftWordOrEscapeNeighbor(textLower, idx - 1))
		{
			count++;
		}
		pos = idx + needleLen;
	}
	return count;
}

bool HasNewUtf8PercentSequence(string text, string originalText)
{
	string textLower = ToAsciiLower(text);
	string origLower = ToAsciiLower(originalText);
	string highChars = "89abcdef";
	string hexLetters = "abcdef";
	int len = textLower.length();
	for (int i = 0; i + 2 < len; i++)
	{
		if (textLower.substr(i, 1) != "%") continue;
		string h1 = textLower.substr(i + 1, 1);
		string h2 = textLower.substr(i + 2, 1);
		if (highChars.find(h1) < 0 || !IsHexDigit(h2)) continue;
		if (hexLetters.find(h1) < 0 && hexLetters.find(h2) < 0) continue;

		string seq3 = textLower.substr(i, 3);
		if (origLower.find(seq3) < 0) return true;
	}
	return false;
}

int CountNewLetterHexEscapes(string textLower, string origLower)
{
	string list = "%2a %2b %2c %2d %2e %2f %3a %3b %3c %3d %3e %3f %5b %5c %5d %5e %5f %7b %7c %7d %7e";
	int total = 0;
	int pos = 0;
	int listLen = list.length();
	while (pos < listLen)
	{
		int sp = list.find(" ", pos);
		string needle = sp < 0 ? list.substr(pos) : list.substr(pos, sp - pos);
		int diff = CountSubstr(textLower, needle) - CountSubstr(origLower, needle);
		if (diff > 0) total += diff;
		if (sp < 0) break;
		pos = sp + 1;
	}
	return total;
}

bool IsLikelyUrlEncodedOutput(string text, string originalText)
{
	if (text.empty() || text.find("%") < 0) return false;

	string noHttpText = StripHttpUrls(text);
	if (noHttpText.find("%") < 0) return false;
	string noHttpOrig = StripHttpUrls(originalText);

	string cleanText = MaskProtectionTokensWithSpaces(noHttpText);
	if (cleanText.find("%") < 0) return false;
	string cleanOrig = MaskProtectionTokensWithSpaces(noHttpOrig);

	string textLower = ToAsciiLower(cleanText);
	string origLower = ToAsciiLower(cleanOrig);

	if (CountSubstr(textLower, "%0a") > CountSubstr(origLower, "%0a")) return true;
	if (CountSubstr(textLower, "%0d") > CountSubstr(origLower, "%0d")) return true;
	if (CountNewLetterHexEscapes(textLower, origLower) > 0) return true;

	string noHttpTextLower = ToAsciiLower(noHttpText);
	string noHttpOrigLower = ToAsciiLower(noHttpOrig);

	int newLeftAdjSpace = CountLeftAdjacentPercent20(noHttpTextLower) - CountLeftAdjacentPercent20(noHttpOrigLower);
	if (newLeftAdjSpace > 0) return true;

	int newBridgedSpace = CountBridgedPercent20(noHttpTextLower) - CountBridgedPercent20(noHttpOrigLower);
	if (newBridgedSpace > 0) return true;

	bool hasNoSpace = noHttpText.find(" ") < 0;

	int newSpace = CountStandalonePercent20(textLower) - CountStandalonePercent20(origLower);

	int newCommonOther = 0;
	int d3 = CountLeftAdjacentEscape(textLower, "%21") - CountLeftAdjacentEscape(origLower, "%21");
	if (d3 > 0) newCommonOther += d3;
	int d7 = CountLeftAdjacentEscape(textLower, "%27") - CountLeftAdjacentEscape(origLower, "%27");
	if (d7 > 0) newCommonOther += d7;

	if (newSpace >= 1 && newCommonOther >= 1) return true;
	if (hasNoSpace && newCommonOther >= 2) return true;

	return false;
}

bool IsEnglishColonSafeguard(string dstLang, string originalText)
{
	string lowerDst = ToAsciiLower(dstLang);
	lowerDst = TrimWhitespace(lowerDst);
	if (lowerDst != "english") return false;
	return originalText.find(":") >= 0 || originalText.find("：") >= 0;
}

int FindHereIsWrapperEnd(string text, string dstLang, string originalText = "")
{
	string lower = ToAsciiLower(text);
	int prefixLen = 0;
	if (lower.find("here is ") == 0) prefixLen = 8;
	else if (lower.find("here's ") == 0) prefixLen = 7;
	else return -1;

	int colonPos = lower.find(":", prefixLen);
	if (colonPos <= prefixLen) return -1;
	if (colonPos - prefixLen > 80) return -1;

	int nl = lower.find("\n");
	if (nl >= 0 && colonPos > nl) return -1;
	int cr = lower.find("\r");
	if (cr >= 0 && colonPos > cr) return -1;

	string header = lower.substr(prefixLen, colonPos - prefixLen);
	string allowed = "abcdefghijklmnopqrstuvwxyz ,-'";
	for (int i = 0, len = header.length(); i < len; i++)
	{
		if (allowed.find(header.substr(i, 1)) < 0) return -1;
	}

	header = TrimWhitespace(header);
	if (header.empty()) return -1;

	bool suppressOutput = IsEnglishColonSafeguard(dstLang, originalText);
	if (header.find("translation") >= 0 || header.find("translated") >= 0 || header.find("subtitle") >= 0 || header.find("caption") >= 0 || (!suppressOutput && header.find("output") >= 0))
	{
		return colonPos + 1;
	}

	string lowerDst = ToAsciiLower(dstLang);
	lowerDst = TrimWhitespace(lowerDst);
	if (!lowerDst.empty())
	{
		if (header == lowerDst || header == "the " + lowerDst || header == "your " + lowerDst)
		{
			return colonPos + 1;
		}
	}

	return -1;
}

string StripInstructionalPrefix(string text, string dstLang = "", string originalText = "")
{
	text = TrimWhitespace(text);
	if (text.empty()) return text;

	bool suppressColonLabels = IsEnglishColonSafeguard(dstLang, originalText);
	if (!suppressColonLabels)
	{
		string lower = ToAsciiLower(text);
		int stripLen = 0;
		if (lower.find("translated subtitle:") == 0) stripLen = 20;
		else if (lower.find("translated text:") == 0) stripLen = 16;
		else if (lower.find("translation:") == 0) stripLen = 12;
		else if (lower.find("output:") == 0) stripLen = 7;

		if (stripLen > 0)
		{
			text = stripLen < text.length() ? text.substr(stripLen) : "";
			text = TrimWhitespace(text);
			return text;
		}
	}

	int hereEnd = FindHereIsWrapperEnd(text, dstLang, originalText);
	if (hereEnd > 0)
	{
		text = hereEnd < text.length() ? text.substr(hereEnd) : "";
		text = TrimWhitespace(text);
		return text;
	}

	return text;
}

bool IsAllowedCodeFenceLanguage(string tag, string dstLang)
{
	string trimmed = tag;
	trimmed = TrimWhitespace(trimmed);
	if (trimmed.empty()) return false;

	string lower = ToAsciiLower(trimmed);

	if (lower == "text" || lower == "txt" || lower == "plain" || lower == "plaintext" || lower == "srt" || lower == "ass" || lower == "ssa" || lower == "vtt" || lower == "sub" || lower == "subtitle" || lower == "subtitles" || lower == "md" || lower == "markdown" || lower == "html" || lower == "xml")
	{
		return true;
	}

	if (trimmed == "ko" || trimmed == "en" || trimmed == "ja" || trimmed == "zh" || trimmed == "fr" || trimmed == "de" || trimmed == "es" || trimmed == "it" || trimmed == "pt" || trimmed == "ru" || trimmed == "ar" || trimmed == "hi" || trimmed == "vi" || trimmed == "th" || trimmed == "id" || trimmed == "nl" || trimmed == "pl" || trimmed == "sv" || trimmed == "tr" || trimmed == "uk" || trimmed == "cs" || trimmed == "ro" || trimmed == "hu" || trimmed == "el" || trimmed == "he")
	{
		return true;
	}

	if (lower == "zh-cn" || lower == "zh-tw" || lower == "zh-hans" || lower == "zh-hant" || lower == "pt-br" || lower == "en-us" || lower == "en-gb" || lower == "ko-kr" || lower == "ja-jp" || lower == "korean" || lower == "english" || lower == "japanese" || lower == "chinese" || lower == "french" || lower == "german" || lower == "spanish" || lower == "italian" || lower == "portuguese" || lower == "russian" || lower == "arabic" || lower == "hindi" || lower == "vietnamese" || lower == "thai" || lower == "indonesian" || lower == "dutch" || lower == "polish" || lower == "swedish" || lower == "turkish" || lower == "ukrainian" || lower == "czech" || lower == "romanian" || lower == "hungarian" || lower == "greek" || lower == "hebrew")
	{
		return true;
	}

	string dstLower = ToAsciiLower(dstLang);
	dstLower = TrimWhitespace(dstLower);
	if (!dstLower.empty())
	{
		if (lower == dstLower) return true;
		if ((dstLower == "korean" && lower == "ko") || (dstLower == "english" && lower == "en") || (dstLower == "japanese" && lower == "ja") || (dstLower == "chinese" && lower == "zh") || (dstLower == "french" && lower == "fr") || (dstLower == "german" && lower == "de") || (dstLower == "spanish" && lower == "es") || (dstLower == "italian" && lower == "it") || (dstLower == "portuguese" && lower == "pt") || (dstLower == "russian" && lower == "ru") || (dstLower == "arabic" && lower == "ar") || (dstLower == "hindi" && lower == "hi") || (dstLower == "vietnamese" && lower == "vi") || (dstLower == "thai" && lower == "th") || (dstLower == "indonesian" && lower == "id") || (dstLower == "dutch" && lower == "nl") || (dstLower == "polish" && lower == "pl") || (dstLower == "swedish" && lower == "sv") || (dstLower == "turkish" && lower == "tr") || (dstLower == "ukrainian" && lower == "uk") || (dstLower == "czech" && lower == "cs") || (dstLower == "romanian" && lower == "ro") || (dstLower == "hungarian" && lower == "hu") || (dstLower == "greek" && lower == "el") || (dstLower == "hebrew" && lower == "he"))
		{
			return true;
		}
	}

	return false;
}

string StripMarkdownCodeFence(string text, string dstLang = "")
{
	text = TrimWhitespace(text);
	int len = text.length();
	if (len < 6) return text;

	int fenceLen = 0;
	while (fenceLen < len && text.substr(fenceLen, 1) == "`") fenceLen++;
	if (fenceLen < 3 || len < fenceLen * 2) return text;

	string fence = text.substr(0, fenceLen);
	if (text.Right(fenceLen) != fence) return text;
	if (len > fenceLen * 2 && text.substr(len - fenceLen - 1, 1) == "`") return text;

	string inner = text.substr(fenceLen, len - fenceLen * 2);
	if (inner.find(fence) >= 0) return text;

	int nl = inner.find("\n");
	if (nl >= 0)
	{
		string firstLine = inner.substr(0, nl);
		firstLine = TrimWhitespace(firstLine);
		if (firstLine.empty() || IsAllowedCodeFenceLanguage(firstLine, dstLang))
		{
			inner = (nl + 1 < inner.length()) ? inner.substr(nl + 1) : "";
		}
	}

	inner = TrimWhitespace(inner);
	return inner;
}

string NormalizeBrTags(string text)
{
	if (text.empty() || text.find("<") < 0) return text;
	string lower = ToAsciiLower(text);
	int len = text.length();
	string outText = "";
	int outPos = 0;
	int pos = 0;
	while (pos < len)
	{
		int idx = lower.find("<br", pos);
		if (idx < 0) break;
		int cur = idx + 3;
		while (cur < len)
		{
			string ch = text.substr(cur, 1);
			if (ch == " " || ch == "\t") cur++;
			else break;
		}
		if (cur < len && text.substr(cur, 1) == "/")
		{
			cur++;
			while (cur < len)
			{
				string ch = text.substr(cur, 1);
				if (ch == " " || ch == "\t") cur++;
				else break;
			}
		}
		if (cur < len && text.substr(cur, 1) == ">")
		{
			outText += text.substr(outPos, idx - outPos) + "\n";
			outPos = cur + 1;
			pos = cur + 1;
		}
		else
		{
			pos = idx + 3;
		}
	}
	if (outPos == 0) return text;
	outText += text.substr(outPos);
	return outText;
}

string DecodeCommonUrlEscapesOutsideHttpUrls(string text)
{
	string lower = ToAsciiLower(text);
	string ret = "";
	int pos = 0;
	int len = text.length();

	while (pos < len)
	{
		int httpIdx = lower.find("http://", pos);
		int httpsIdx = lower.find("https://", pos);
		int urlStart = -1;
		if (httpIdx >= 0) urlStart = httpIdx;
		if (httpsIdx >= 0 && (urlStart < 0 || httpsIdx < urlStart)) urlStart = httpsIdx;

		if (urlStart < 0)
		{
			ret += DecodeCommonUrlEscapes(text.substr(pos));
			break;
		}

		if (urlStart > pos)
		{
			ret += DecodeCommonUrlEscapes(text.substr(pos, urlStart - pos));
		}

		int urlEnd = urlStart;
		while (urlEnd < len)
		{
			string ch = text.substr(urlEnd, 1);
			if (IsWhitespaceChar(ch) || ch == ")" || ch == "]" || ch == ">" || ch == "\"" || ch == "'") break;
			urlEnd++;
		}
		ret += text.substr(urlStart, urlEnd - urlStart);
		pos = urlEnd;
	}

	return ret;
}

string CleanTranslatedText(string ret, string dstLang = "", string originalText = "")
{
	ret = StripThinkingBlocks(ret);
	if (IsLikelyUrlEncodedOutput(ret, originalText))
	{
		ret = DecodeCommonUrlEscapesOutsideHttpUrls(ret);
	}
	ret = NormalizeBrTags(ret);
	ret.replace("\r\n", "\n");
	ret.replace("\r", "\n");
	ret = TrimWhitespace(ret);
	int origTripleBackticks = CountSubstr(originalText, "```");
	for (int i = 0; i < 4; i++)
	{
		string prev = ret;
		if (CountSubstr(ret, "```") > origTripleBackticks) ret = StripMarkdownCodeFence(ret, dstLang);
		ret = StripInstructionalPrefix(ret, dstLang, originalText);
		if (CountSubstr(ret, "```") > origTripleBackticks) ret = StripMarkdownCodeFence(ret, dstLang);
		if (ret == prev) break;
	}
	while (ret.find("\n\n") >= 0) ret.replace("\n\n", "\n");
	ret = TrimWhitespace(ret);
	return ret;
}

bool ContainsUrlEncodedToken(string text, string originalText = "")
{
	if (IsLikelyUrlEncodedOutput(text, originalText)) return true;

	string cleanText = StripHttpUrls(text);
	if (cleanText.find("%") < 0) return false;
	string cleanOrig = StripHttpUrls(originalText);
	if (HasNewUtf8PercentSequence(cleanText, cleanOrig)) return true;

	return false;
}

bool HasInstructionalWrapper(string text, string dstLang = "", string originalText = "")
{
	string probe = text;
	probe = TrimWhitespace(probe);
	if (HasUnclosedThinkingTag(probe)) return true;

	string lower = ToAsciiLower(probe);
	bool suppressColonLabels = IsEnglishColonSafeguard(dstLang, originalText);

	if (FindHereIsWrapperEnd(probe, dstLang, originalText) > 0) return true;
	if (!suppressColonLabels)
	{
		if (lower.find("translation:") == 0 || lower.find("translated text:") == 0) return true;
		if (lower.find("translated subtitle:") == 0 || lower.find("output:") == 0) return true;
	}
	if (CountSubstr(probe, "```") > CountSubstr(originalText, "```")) return true;
	return false;
}

bool IsInvalidCleanedOutput(string cleaned, array<string> &in protectedTokens, array<string> &in protectedParts, string originalText, string dstLang = "")
{
	if (cleaned.empty()) return true;
	if (!HasTranslatableText(cleaned, protectedTokens)) return true;
	if (ContainsThinkingTag(cleaned)) return true;
	if (HasInstructionalWrapper(cleaned, dstLang, originalText)) return true;
	if (ContainsUrlEncodedToken(cleaned, originalText)) return true;
	if (MissingProtectedToken(cleaned, protectedTokens)) return true;
	if (HasInvalidProtectedTokens(cleaned, protectedTokens, protectedParts)) return true;
	if (HasUnexpectedProtectedToken(cleaned, originalText, protectedTokens)) return true;
	return false;
}

int GetQualityDefectScore(string raw, string cleaned, string originalText, array<string> &in protectedTokens, array<string> &in protectedParts, string dstLang = "")
{
	if (raw.empty()) return 100;

	string visibleRaw = StripThinkingBlocks(raw);
	string trimmedVisible = visibleRaw;
	trimmedVisible = TrimWhitespace(trimmedVisible);

	if (cleaned.empty() || trimmedVisible.empty() || !HasTranslatableText(cleaned, protectedTokens)) return 90;

	int score = 0;
	if (MissingProtectedToken(cleaned, protectedTokens)) score += 50;
	else if (HasInvalidProtectedTokens(cleaned, protectedTokens, protectedParts)) score += 30;
	if (HasUnexpectedProtectedToken(cleaned, originalText, protectedTokens)) score += 30;
	if (ContainsUrlEncodedToken(cleaned, originalText)) score += 30;
	else if (IsLikelyUrlEncodedOutput(visibleRaw, originalText)) score += 10;
	if (ContainsThinkingTag(cleaned) || HasInstructionalWrapper(cleaned, dstLang, originalText)) score += 30;
	if (HasUnclosedThinkingTag(raw)) score += 20;
	return score;
}

bool NeedsQualityRetry(string raw, string cleaned, string originalText, array<string> &in protectedTokens, array<string> &in protectedParts, string dstLang = "")
{
	if (!EnableQualityRetry || GetEffectiveMaxQualityRetries() <= 0) return false;
	if (raw.empty()) return false;
	if (IsInvalidCleanedOutput(cleaned, protectedTokens, protectedParts, originalText, dstLang)) return true;

	string visibleRaw = StripThinkingBlocks(raw);
	if (IsLikelyUrlEncodedOutput(visibleRaw, originalText)) return true;

	return false;
}

string Translate(string Text, string &in SrcLang, string &in DstLang)
{
	if (DebugMode) HostOpenConsole();

	string trimmedInput = Text;
	trimmedInput = TrimWhitespace(trimmedInput);
	if (trimmedInput.empty()) return "";

	string url = "";
	if (http_url_normalized && !http_url.empty())
	{
		if (http_url.substr(http_url.length() - 1, 1) == "/") url = http_url;
	}
	else
	{
		url = NormalizeBaseUrl(http_url);
	}

	if (url.empty())
	{
		SetLastError("Server URL is invalid. Use an http:// or https:// URL without credentials, query strings, or fragments.");
		string debugMsg = DebugReturn(last_error);
		if (!debugMsg.empty())
		{
			SrcLang = "UTF8";
			DstLang = "UTF8";
		}
		return debugMsg;
	}

	string SendHeader = BuildSendHeader();
	if (SendHeader.empty())
	{
		SetLastError("API key is invalid. Re-enter a valid key without spaces or control characters.");
		string debugMsg = DebugReturn(last_error);
		if (!debugMsg.empty())
		{
			SrcLang = "UTF8";
			DstLang = "UTF8";
		}
		return debugMsg;
	}

	string safeSrcLang = SanitizeLangName(SrcLang);
	string safeDstLang = SanitizeLangName(DstLang);
	if (safeDstLang.empty())
	{
		SetLastError("Target language is missing.");
		string debugMsg = DebugReturn(last_error);
		if (!debugMsg.empty())
		{
			SrcLang = "UTF8";
			DstLang = "UTF8";
		}
		return debugMsg;
	}

	string cacheKey = BuildCacheKey(url, Text, safeSrcLang, safeDstLang);
	string cached = GetCachedTranslation(cacheKey);
	if (!cached.empty())
	{
		last_error = "";
		SrcLang = "UTF8";
		DstLang = "UTF8";
		return cached;
	}

	array<string> protectedTokens;
	array<string> protectedParts;
	bool protectionOverflow = false;
	string requestText = ProtectMarkup(Text, protectedTokens, protectedParts, protectionOverflow);
	if (protectionOverflow)
	{
		SetLastError("Subtitle contains too many markup fragments to protect safely.");
		string debugMsg = DebugReturn(last_error);
		if (!debugMsg.empty())
		{
			SrcLang = "UTF8";
			DstLang = "UTF8";
		}
		return debugMsg;
	}
	if (!HasTranslatableText(requestText, protectedTokens))
	{
		last_error = "";
		SrcLang = "UTF8";
		DstLang = "UTF8";
		return Text;
	}

	bool hasProtectedTokens = protectedTokens.size() > 0;
	string langPrompt = (safeSrcLang.empty() ? "Translate the subtitle" : "Translate from " + safeSrcLang) + " to " + safeDstLang + ".";
	string raw = SendTranslationRequest(url, SendHeader, BuildSystemPrompt(langPrompt, false, hasProtectedTokens), requestText);
	string ret = raw.empty() ? "" : CleanTranslatedText(raw, safeDstLang, Text);

	if (NeedsQualityRetry(raw, ret, Text, protectedTokens, protectedParts, safeDstLang))
	{
		int bestScore = GetQualityDefectScore(raw, ret, Text, protectedTokens, protectedParts, safeDstLang);
		int maxRetries = GetEffectiveMaxQualityRetries();

		for (int i = 0; i < maxRetries; i++)
		{
			string retryRaw = SendTranslationRequest(url, SendHeader, BuildSystemPrompt(langPrompt, true, hasProtectedTokens), requestText);
			string retryRet = retryRaw.empty() ? "" : CleanTranslatedText(retryRaw, safeDstLang, Text);

			if (!retryRet.empty())
			{
				bool curInvalid = ret.empty() || IsInvalidCleanedOutput(ret, protectedTokens, protectedParts, Text, safeDstLang);
				bool retryInvalid = IsInvalidCleanedOutput(retryRet, protectedTokens, protectedParts, Text, safeDstLang);
				bool retryNeedsMore = NeedsQualityRetry(retryRaw, retryRet, Text, protectedTokens, protectedParts, safeDstLang);
				int retryScore = GetQualityDefectScore(retryRaw, retryRet, Text, protectedTokens, protectedParts, safeDstLang);

				bool takeRetry = false;
				if (curInvalid)
				{
					if (!retryInvalid || ret.empty() || retryScore < bestScore) takeRetry = true;
				}
				else
				{
					if (!retryInvalid && (!retryNeedsMore || retryScore < bestScore)) takeRetry = true;
				}

				if (takeRetry)
				{
					raw = retryRaw;
					ret = retryRet;
					bestScore = retryScore;
					if (!retryInvalid && !retryNeedsMore) break;
				}
			}
		}
	}

	if (!ret.empty() && IsInvalidCleanedOutput(ret, protectedTokens, protectedParts, Text, safeDstLang))
	{
		SetLastError("Model output failed subtitle format validation.");
		ret = "";
	}

	if (ret.empty())
	{
		if (last_error.empty()) SetLastError("No translation content in response.");
		ret = DebugReturn(last_error);
		if (!ret.empty())
		{
			SrcLang = "UTF8";
			DstLang = "UTF8";
		}
	}
	else
	{
		last_error = "";
		ret = RestoreMarkup(ret, protectedTokens, protectedParts);
		SrcLang = "UTF8";
		DstLang = "UTF8";
		PutCachedTranslation(cacheKey, ret);
	}

	return ret;
}
