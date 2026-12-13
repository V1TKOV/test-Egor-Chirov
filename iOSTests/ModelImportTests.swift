import XCTest
import UniformTypeIdentifiers
@testable import HandCube

final class ModelImportTests:XCTestCase {
    private let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at:root) }
    func testFileFilterAndSingleCopy() throws {
        XCTAssertEqual(Set(ModelShelf.types.compactMap{$0.preferredFilenameExtension}),Set(["usdz","obj","zip"]))
        XCTAssertFalse(ModelShelf.types.contains{$0.conforms(to:.folder)})
        XCTAssertThrowsError(try ModelImport.prepare(root))
        let source=root.appendingPathComponent("v8-engine.usdz")
        let bytes=Data([1,2,3])
        try bytes.write(to:source)
        let library=root.appendingPathComponent("Library")
        for expected in ["v8-engine.usdz","v8-engine (2).usdz"] {
            let job=try ModelImport.prepare(source)
            let file=try job.commit("v8-engine.usdz",library:library)
            XCTAssertEqual(ModelShelf.name(file),expected)
            XCTAssertEqual(try Data(contentsOf:ModelShelf.resolve(file)),bytes)
        }
    }
    func testNestedArchiveWithMaterialsAndMultipleModels() throws {
        let zip=root.appendingPathComponent("Kit.ZIP")
        try XCTUnwrap(Data(base64Encoded:"UEsDBBQAAAAIAMNqjV2IkFKiRAAAAF8AAAARAAAAa2l0L21lc2gvYm9keS5vYmrLLcnJyUxSSMpPqdTLLcnhygczucoUDEAQSBtCaQMQi6usBMItQfAMuUqLU4FaFYpLUlNzuNIUDPUNFYz0jRSM9Y25AFBLAwQUAAAACADDao1ddu7CWi8AAAAxAAAAEQAAAGtpdC9tZXNoL2JvZHkubXRsy0stzy3JUSguSU3N4fJOUTAEQa7cxIJ4IEdPTz8zNzE9tVi/IDEzr0SvIC+dCwBQSwMEFAAAAAgAw2qNXTMzCnE/AAAARAAAABQAAABraXQvaW1hZ2VzL3BhaW50LnBuZ+sM8HPn5ZLiYmBg4PX0cAkC0owgzMECJLfK8DABKW5PF8eQilvJKT/4GRhZGRnVJR6nAYUZPF39XNY5JTQBAFBLAwQUAAAACADDao1diJBSokQAAABfAAAADQAAAGtpdC9leHRyYS5PQkrLLcnJyUxSSMpPqdTLLcnhygczucoUDEAQSBtCaQMQi6usBMItQfAMuUqLU4FaFYpLUlNzuNIUDPUNFYz0jRSM9Y25AFBLAwQUAAAACADDao1dfVV2+AYAAAAEAAAACAAAAGRvY3MudHh0K87OLAAAUEsBAhQDFAAAAAgAw2qNXYiQUqJEAAAAXwAAABEAAAAAAAAAAAAAAIABAAAAAGtpdC9tZXNoL2JvZHkub2JqUEsBAhQDFAAAAAgAw2qNXXbuwlovAAAAMQAAABEAAAAAAAAAAAAAAIABcwAAAGtpdC9tZXNoL2JvZHkubXRsUEsBAhQDFAAAAAgAw2qNXTMzCnE/AAAARAAAABQAAAAAAAAAAAAAAIAB0QAAAGtpdC9pbWFnZXMvcGFpbnQucG5nUEsBAhQDFAAAAAgAw2qNXYiQUqJEAAAAXwAAAA0AAAAAAAAAAAAAAIABQgEAAGtpdC9leHRyYS5PQkpQSwECFAMUAAAACADDao1dfVV2+AYAAAAEAAAACAAAAAAAAAAAAAAAgAGxAQAAZG9jcy50eHRQSwUGAAAAAAUABQAxAQAA3QEAAAAA")).write(to:zip)
        let job=try ModelImport.prepare(zip)
        XCTAssertEqual(Set(job.models),Set(["kit/mesh/body.obj","kit/extra.OBJ"]))
        let file=try job.commit("kit/mesh/body.obj",library:root)
        try FileManager.default.removeItem(at:zip)
        let mesh=try ModelShelf.resolve(file)
        let dir=mesh.deletingLastPathComponent()
        XCTAssertTrue(FileManager.default.fileExists(atPath:dir.appendingPathComponent("body.mtl").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath:dir.deletingLastPathComponent().appendingPathComponent("images/paint.png").path))
        XCTAssertFalse(try Assembly.load(file).parts.isEmpty)
    }
    func testContainerAliasAndNames() throws {
        let storage=root.appendingPathComponent("Storage",isDirectory:true)
        let alias=root.appendingPathComponent("Alias",isDirectory:true)
        try FileManager.default.createDirectory(at:storage,withIntermediateDirectories:true)
        try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:storage)
        let file=root.appendingPathComponent("V8 двигатель #1.usdz")
        let bytes=Data([1,2,3])
        try bytes.write(to:file)
        let job=try ModelImport.prepare(file)
        let target=try job.commit(file.lastPathComponent,library:alias)
        let viaStorage=storage.appendingPathComponent(target.lastPathComponent)
        XCTAssertEqual(ModelShelf.name(target),file.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf:ModelShelf.resolve(viaStorage)),bytes)
        XCTAssertEqual(try Data(contentsOf:ModelShelf.resolve(target)),bytes)
    }
    func testArchivePathVariantsAndDuplicates() throws {
        let zip=root.appendingPathComponent("Models.zip")
        try XCTUnwrap(Data(base64Encoded:"UEsDBBQAAAAIAMZsjV1DvrfoAwAAAAEAAAARAAAALi9raXQvLy4vcGFydC5vYmpLBABQSwMEFAAAAAgAxmyNXUO+t+gDAAAAAQAAAAwAAABraXQvcGFydC5vYmpLBABQSwMEFAAAAAgAxmyNXfnvvnEDAAAAAQAAAAwAAABraXRccGFydC5vYmpLAgBQSwMEFAAAAAgAxmyNXeLWiA0IAAAABgAAABAAAABraXQvLi4vLkRTX1N0b3Jly0zPyy9KBQBQSwMEFAAAAAgAxmyNXeLWiA0IAAAABgAAABMAAABfX01BQ09TWC8uX3BhcnQub2Jqy0zPyy9KBQBQSwMEFAAAAAgAxmyNXfGGbHoFAAAAAwAAAAsAAABraXQvbWFwLnBuZ8vPSwUAUEsDBBQAAAAIAMZsjV1misoRBQAAAAMAAAANAAAAa2l0Ly4vbWFwLnBuZyspzwcAUEsBAhQDFAAAAAgAxmyNXUO+t+gDAAAAAQAAABEAAAAAAAAAAAAAAIABAAAAAC4va2l0Ly8uL3BhcnQub2JqUEsBAhQDFAAAAAgAxmyNXUO+t+gDAAAAAQAAAAwAAAAAAAAAAAAAAIABMgAAAGtpdC9wYXJ0Lm9ialBLAQIUAxQAAAAIAMZsjV35775xAwAAAAEAAAAMAAAAAAAAAAAAAACAAV8AAABraXRccGFydC5vYmpQSwECFAMUAAAACADGbI1d4taIDQgAAAAGAAAAEAAAAAAAAAAAAAAAgAGMAAAAa2l0Ly4uLy5EU19TdG9yZVBLAQIUAxQAAAAIAMZsjV3i1ogNCAAAAAYAAAATAAAAAAAAAAAAAACAAcIAAABfX01BQ09TWC8uX3BhcnQub2JqUEsBAhQDFAAAAAgAxmyNXfGGbHoFAAAAAwAAAAsAAAAAAAAAAAAAAIAB+wAAAGtpdC9tYXAucG5nUEsBAhQDFAAAAAgAxmyNXWaKyhEFAAAAAwAAAA0AAAAAAAAAAAAAAIABKQEAAGtpdC8uL21hcC5wbmdQSwUGAAAAAAcABwCmAQAAWQEAAAAA")).write(to:zip)
        let job=try ModelImport.prepare(zip)
        XCTAssertEqual(Set(job.models),Set(["kit/part.obj","kit/part (2).obj"]))
        XCTAssertEqual(job.skipped,["kit/map.png"])
        let target=try job.commit("kit/part (2).obj",library:root)
        XCTAssertEqual(try String(contentsOf:ModelShelf.resolve(target),encoding:.utf8),"b")
    }
    func testRootBoundaries() throws {
        for path in ["../a.obj","/a.obj","kit/../../a.obj","C:\\models\\a.obj","..\\outside.obj"] {
            XCTAssertThrowsError(try ModelImport.destination(path,in:root))
        }
        XCTAssertEqual(try ModelImport.relativePath(".//kit/./B\\model.obj"),"kit/B/model.obj")
    }
    func testRejectsUnsafeAndBrokenArchives() throws {
        let zip=root.appendingPathComponent("Kit.zip")
        try XCTUnwrap(Data(base64Encoded:"UEsDBBQAAAAIAMNqjV2IkFKiRAAAAF8AAAANAAAALi4vZXNjYXBlLm9iasstycnJTFJIyk+p1MstyeHKBzO5yhQMQBBIG0JpAxCLq6wEwi1B8Ay5SotTgVoViktSU3O40hQM9Q0VjPSNFIz1jbkAUEsBAhQDFAAAAAgAw2qNXYiQUqJEAAAAXwAAAA0AAAAAAAAAAAAAAIABAAAAAC4uL2VzY2FwZS5vYmpQSwUGAAAAAAEAAQA7AAAAbwAAAAAA")).write(to:zip)
        XCTAssertThrowsError(try ModelImport.prepare(zip)) { XCTAssertTrue($0 is EntryIssue) }
        try Data([0,1,2]).write(to:zip)
        XCTAssertThrowsError(try ModelImport.prepare(zip))
    }
}
