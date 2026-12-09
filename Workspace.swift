//
//  Workspace.swift
//  
//
//  Created by Andrey Yurkevich on 06.12.25.
//

import ProjectDescription

private let workspaceName = "ReefrWallet"

let workspace =  Workspace(
    name: workspaceName,
    projects: ["."],
    schemes: [
        .scheme(name: "\(workspaceName)-Workspace", hidden: true),
        .scheme(name: "Generate Project", hidden: false)
    ],
    generationOptions: .options(lastXcodeUpgradeCheck: Version(27, 2, 0))
)
