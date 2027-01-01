import AppKit
import CryptoKit
import Security
import SwiftUI

// How replies sound. The supplied profile is in MyVoice.json, which build.sh puts inside the program when it is in this folder.
// It is private, so it is left out of the repository and the ZIP. Without it, a plain profile is used.

struct VoiceExample:Codable, Equatable, Identifiable { let id, title, relationship, situation, reply, group:String; var tags=[String](), localOnly=true }
struct Relation:Codable, Equatable, Identifiable { let id, label, opening, closing:String; var initial=false; var approach="" }
struct Voice:Codable, Equatable { var name="", initial="", rules="", relations=[Relation](), examples=[VoiceExample](), institutions=[String]() }
let plainVoice=Voice(rules:"""
    Write in British English. Be clear, friendly and direct. Start with the main point.
    A thank-you needs only one sentence. If the answer is no, say it near the start.
    Avoid long dashes, business jargon and exaggerated compliments.
    """,relations:[Relation(id:"peer",label:"Familiar colleague",opening:"Hi",closing:"Best,",approach:"Practical and relaxed."),
                   Relation(id:"admin",label:"Administrator or partner",opening:"Hi",closing:"All the best,",approach:"Thank briefly and answer directly."),
                   Relation(id:"senior",label:"Senior colleague",opening:"Hi",closing:"Best,",approach:"Respectful. State reservations plainly."),
                   Relation(id:"student",label:"Student or junior",opening:"Dear",closing:"All the best,",approach:"Separate guidance from decisions. No jokes or emojis."),
                   Relation(id:"external",label:"Editor or external contact",opening:"Dear",closing:"Kind regards,",approach:"Courteous and substantive."),
                   Relation(id:"support",label:"Supplier or support",opening:"Hi",closing:"All the best,",approach:"State the request. Keep it short.")])
let suppliedVoice:Voice={ (try? mailScript("voice")).flatMap{try? JSONDecoder().decode(Voice.self,from:Data($0.utf8))} ?? plainVoice }()
