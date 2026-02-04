//
//  Item.swift
//  GreenLens
//
//  Created by Utkarsh Kushwaha on 03/02/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
