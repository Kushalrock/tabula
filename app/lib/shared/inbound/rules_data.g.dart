// GENERATED from rules/*.json by server/src/inbound/gen-dart.ts (bun run gen). Do not edit.

const rulesJson = r'''
[
 {
  "id": "axis",
  "name": "Axis Bank",
  "about": "Starter patterns written from public alert formats; refine with real messages.",
  "email_senders": [
   "alerts@axisbank.com",
   "cc.alerts@axisbank.com"
  ],
  "sms_senders": [
   "AXISBK",
   "AXISBN"
  ],
  "app_packages": [
   "com.axis.mobile"
  ],
  "ignore": [],
  "patterns": [
   {
    "direction": "expense",
    "regex": "(?:INR|Rs\\.?)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) (?:has been )?debited from A/c no\\. XX(?<last4>\\d{4}) .*?(?:UPI/[^/]+/[^/]+/|towards )(?<merchant>[A-Za-z][^/.]+)"
   },
   {
    "direction": "expense",
    "regex": "Transaction Amount:\\s*INR (?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?).*?Merchant Name:\\s*(?<merchant>[^\\n]+?)\\s+Axis Bank Credit Card No\\.?\\s*XX(?<last4>\\d{4})"
   }
  ],
  "samples": [
   {
    "text": "INR 450.00 debited from A/c no. XX3456 on 02-12-2026 at 20:15:33 IST. UPI/P2M/433612345678/SWIGGY",
    "expect": {
     "direction": "expense",
     "amount": 45000,
     "last4": "3456",
     "merchant": "SWIGGY",
     "rule": "axis"
    }
   },
   {
    "text": "Transaction Amount: INR 1,240.00 Merchant Name: BRITTOS Axis Bank Credit Card No. XX4417 Date & Time: 02-12-2026",
    "expect": {
     "direction": "expense",
     "amount": 124000,
     "last4": "4417",
     "merchant": "BRITTOS",
     "rule": "axis"
    }
   }
  ]
 },
 {
  "id": "generic",
  "name": "Any bank (fallback)",
  "about": "Tried after a bank's own patterns. Indian-style alerts: Rs./INR/₹ amounts, debited/credited wording.",
  "email_senders": [],
  "sms_senders": [],
  "app_packages": [],
  "ignore": [
   "\\bOTP\\b",
   "one[- ]time password",
   "\\bdeclined\\b",
   "\\b(?:has|was) failed\\b|\\btransaction failed\\b",
   "statement (?:is|has been) (?:ready|generated)",
   "minimum amount due",
   "payment (?:is )?due",
   "\\bwill be (?:auto[- ]?)?(?:debited|charged|deducted|credited)\\b",
   "\\bpre-?approved\\b",
   "\\bapply now\\b"
  ],
  "patterns": [
   {
    "direction": "expense",
    "regex": "(?:Rs\\.?|INR|₹)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?)\\s*(?:has\\s+been\\s+|was\\s+|is\\s+)?(?:debited|spent|paid|deducted|withdrawn|charged)"
   },
   {
    "direction": "expense",
    "regex": "(?:debited|spent|used|charged|paid)\\b[^.]{0,80}?(?:Rs\\.?|INR|₹)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?)"
   },
   {
    "direction": "income",
    "regex": "(?:Rs\\.?|INR|₹)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?)\\s*(?:has\\s+been\\s+|was\\s+|is\\s+)?(?:credited|received|deposited|refunded)"
   },
   {
    "direction": "income",
    "regex": "(?:credited|received|deposited|refunded)\\b[^.]{0,80}?(?:Rs\\.?|INR|₹)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?)"
   },
   {
    "direction": "expense",
    "regex": "card\\s+(?:no\\.?\\s*)?(?:ending(?: with)?\\s*)?[x*•]*\\d{4}\\b[^.]{0,48}?\\b(?:for|of)\\s+(?:Rs\\.?|INR|₹)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?)\\s+(?:at\\s+(?<merchant>[A-Za-z][^.]*?)(?=\\s+on\\s+\\d|\\.|$)|on\\b)"
   }
  ],
  "samples": [
   {
    "text": "Dear Customer, Rs.450.00 has been debited from account **1234 to VPA swiggy@icici SWIGGY on 02-12-26.",
    "expect": {
     "direction": "expense",
     "amount": 45000,
     "last4": "1234"
    }
   },
   {
    "text": "INR 28,000.00 credited to your A/c XX9876 on 01-Dec-26 by NEFT from MOSAIC FOODS.",
    "expect": {
     "direction": "income",
     "amount": 2800000,
     "last4": "9876"
    }
   },
   {
    "text": "₹1,240 spent on your card ending 4417 at Britto's.",
    "expect": {
     "direction": "expense",
     "amount": 124000,
     "last4": "4417"
    }
   },
   {
    "text": "Your OTP for transaction of Rs. 1,240.00 is 482913.",
    "expect": null
   },
   {
    "text": "Your transaction of Rs. 500 was declined.",
    "expect": null
   },
   {
    "text": "Your credit card statement is ready. Total due Rs 48,210.",
    "expect": null
   },
   {
    "text": "Thank you for using your Bank Credit Card ending 4417 for Rs 1240.00 at SWIGGY on 02-12-2026 20:15:33.",
    "expect": {
     "direction": "expense",
     "amount": 124000,
     "last4": "4417",
     "merchant": "SWIGGY",
     "rule": "generic"
    }
   },
   {
    "text": "Rs.500 will be debited from your A/c XX1234 on 05-12-26 towards your SIP.",
    "expect": null
   },
   {
    "text": "Get 10% cashback up to Rs 150 on your Credit Card for transactions of Rs 500 at Amazon. T&C apply.",
    "expect": null
   }
  ]
 },
 {
  "id": "hdfc",
  "name": "HDFC Bank",
  "about": "Starter patterns written from public alert formats; refine with real messages.",
  "email_senders": [
   "alerts@hdfcbank.net",
   "alerts@hdfcbank.bank.in"
  ],
  "sms_senders": [
   "HDFCBK",
   "HDFCBN"
  ],
  "app_packages": [
   "com.snapwork.hdfc",
   "com.hdfcbank.payzapp"
  ],
  "ignore": [],
  "patterns": [
   {
    "direction": "income",
    "regex": "(?:Rs\\.?|INR)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) deposited in HDFC Bank A/c \\**X*(?<last4>\\d{4}) on [^ ]+ for (?:NEFT|IMPS|RTGS) Cr-[A-Z0-9]+-(?<merchant>[^-]+?)-"
   },
   {
    "direction": "expense",
    "regex": "Sent Rs\\.?\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?)\\s+From HDFC Bank A/C \\**X*(?<last4>\\d{4})\\s+To (?<merchant>.+?)\\s+On \\d"
   },
   {
    "direction": "expense",
    "regex": "Credit Card ending (?<last4>\\d{4}) for (?:Rs\\.?|INR)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) at (?<merchant>.+?) on \\d"
   },
   {
    "direction": "expense",
    "regex": "Rs\\.?\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) has been debited from (?:account|A/c) \\**X*(?<last4>\\d{4}) to VPA \\S+ (?<merchant>.+?) on \\d"
   },
   {
    "direction": "income",
    "regex": "Rs\\.?\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) (?:is|has been) successfully credited to your account \\**X*(?<last4>\\d{4}) by VPA \\S+ (?<merchant>.+?) on \\d"
   }
  ],
  "samples": [
   {
    "text": "Thank you for using your HDFC Bank Credit Card ending 4417 for Rs 1240.00 at SWIGGY on 02-12-2026 20:15:33.",
    "expect": {
     "direction": "expense",
     "amount": 124000,
     "last4": "4417",
     "merchant": "SWIGGY",
     "rule": "hdfc"
    }
   },
   {
    "text": "Dear Customer, Rs.450.00 has been debited from account **1234 to VPA swiggy@icici SWIGGY LIMITED on 02-12-26. Your UPI transaction reference number is 433612345678.",
    "expect": {
     "direction": "expense",
     "amount": 45000,
     "last4": "1234",
     "merchant": "SWIGGY LIMITED",
     "rule": "hdfc"
    }
   },
   {
    "text": "Dear Customer, Rs.650.00 is successfully credited to your account **1234 by VPA kabir@okaxis KABIR MEHTA on 01-12-26.",
    "expect": {
     "direction": "income",
     "amount": 65000,
     "last4": "1234",
     "merchant": "KABIR MEHTA",
     "rule": "hdfc"
    }
   },
   {
    "text": "Update! INR 52,000.00 deposited in HDFC Bank A/c XX1234 on 01-DEC-26 for NEFT Cr-ACME0000123-ACME PVT LTD-Sam Rao-000123456789.Avl bal INR 60,100.00. Cheque deposits in A/C are subject to clearing",
    "expect": {
     "direction": "income",
     "amount": 5200000,
     "last4": "1234",
     "merchant": "ACME PVT LTD",
     "rule": "hdfc"
    }
   },
   {
    "text": "Sent Rs.250.00\nFrom HDFC Bank A/C *1234\nTo SWIGGY LIMITED\nOn 02/12/26\nRef 123456789012\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808",
    "expect": {
     "direction": "expense",
     "amount": 25000,
     "last4": "1234",
     "merchant": "SWIGGY LIMITED",
     "rule": "hdfc"
    }
   }
  ]
 },
 {
  "id": "icici",
  "name": "ICICI Bank",
  "about": "Starter patterns written from public alert formats; refine with real messages.",
  "email_senders": [
   "credit_cards@icicibank.com",
   "customernotification@icicibank.com",
   "alert@icicibank.com"
  ],
  "sms_senders": [
   "ICICIB",
   "ICICIT"
  ],
  "app_packages": [
   "com.csam.icici.bank.imobile"
  ],
  "ignore": [],
  "patterns": [
   {
    "direction": "expense",
    "regex": "Credit Card XX(?<last4>\\d{4}) has been used for a transaction of INR (?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) on .+? Info:?\\s*(?<merchant>[^.]+)"
   },
   {
    "direction": "expense",
    "regex": "(?:Acct|Account) XX(?<last4>\\d{4}) (?:is|has been) debited (?:with|for) (?:Rs\\.?|INR)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?)(?: on [^;.]+?)?[;.]?\\s*(?:(?<merchant>[A-Za-z][^.;]+?) credited)?"
   }
  ],
  "samples": [
   {
    "text": "Your ICICI Bank Credit Card XX4417 has been used for a transaction of INR 1,240.00 on Dec 02, 2026 at 08:15:33. Info: SWIGGY.",
    "expect": {
     "direction": "expense",
     "amount": 124000,
     "last4": "4417",
     "merchant": "SWIGGY",
     "rule": "icici"
    }
   },
   {
    "text": "ICICI Bank Acct XX5512 debited for Rs 2,000.00 on 01-Dec-26; RIYA SHAH credited. UPI:433612345678.",
    "expect": {
     "direction": "expense",
     "amount": 200000,
     "last4": "5512",
     "rule": "generic"
    }
   }
  ]
 },
 {
  "id": "sbi",
  "name": "State Bank of India",
  "about": "Starter patterns written from public alert formats; refine with real messages.",
  "email_senders": [
   "donotreply.sbiatm@alerts.sbi.co.in",
   "cbssbi.cas@alerts.sbi.co.in",
   "onlinesbicard@sbicard.com"
  ],
  "sms_senders": [
   "SBIINB",
   "SBIUPI",
   "ATMSBI",
   "SBICRD"
  ],
  "app_packages": [
   "com.sbi.lotusintouch",
   "com.sbi.upi",
   "com.sbi.SBIFreedomPlus"
  ],
  "ignore": [],
  "patterns": [
   {
    "direction": "expense",
    "regex": "A/C X+(?<last4>\\d{4}) debited by (?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) on date \\S+ trf to (?<merchant>.+?) Refno"
   },
   {
    "direction": "expense",
    "regex": "A/c X+(?<last4>\\d{4}) (?:has been )?debited by (?:Rs\\.?|INR)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) on .+? (?:trf to|transfer to) (?<merchant>.+?)(?: Refno| Ref No|\\.|$)"
   },
   {
    "direction": "income",
    "regex": "A/c X+(?<last4>\\d{4}) (?:has been )?credited by (?:Rs\\.?|INR)\\s*(?<amount>\\d[\\d,]*(?:\\.\\d{1,2})?) on .+? (?:transfer from|by) (?<merchant>.+?)(?: Ref No| Refno|\\.|$)"
   }
  ],
  "samples": [
   {
    "text": "Dear UPI user A/C X1234 debited by 450.0 on date 02Dec26 trf to SWIGGY Refno 433612345678.",
    "expect": {
     "direction": "expense",
     "amount": 45000,
     "last4": "1234",
     "merchant": "SWIGGY",
     "rule": "sbi"
    }
   },
   {
    "text": "Dear SBI User, your A/c X5678 debited by Rs.450.00 on 02Dec26 transfer to SWIGGY Ref No 433612345678.",
    "expect": {
     "direction": "expense",
     "amount": 45000,
     "last4": "5678",
     "merchant": "SWIGGY",
     "rule": "sbi"
    }
   },
   {
    "text": "Dear SBI User, your A/c X5678 credited by Rs.25,000.00 on 01Dec26 transfer from ARJUN RAO Ref No 433612345679.",
    "expect": {
     "direction": "income",
     "amount": 2500000,
     "last4": "5678",
     "merchant": "ARJUN RAO",
     "rule": "sbi"
    }
   }
  ]
 }
]
''';
