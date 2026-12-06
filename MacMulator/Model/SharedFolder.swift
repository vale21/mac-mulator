//
//  SharedFolder.swift
//  MacMulator
//
//  Created by Vale on 30/11/2026.
//

import Foundation

enum SharedFoldersBackend {
    case spice
    case virtFS
    case virtioFS
    case none
}

class SharedFolder: Codable {
    var path: String
    var readOnly: Bool

    var name: String {
        (path as NSString).lastPathComponent
    }

    init(path: String, readOnly: Bool) {
        self.path = path
        self.readOnly = readOnly
    }
}
