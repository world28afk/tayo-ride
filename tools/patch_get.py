import io
import re

p = 'TayoRide/Services/API/APIService.swift'
s = io.open(p, encoding='utf-8').read()

s = s.replace(
    '''    @discardableResult
    public func loadVehicles() async throws -> [Vehicle] {
        let json = try await client.post(path: APIEndpoint.myMotorList)''',
    '''    @discardableResult
    public func loadVehicles() async throws -> [Vehicle] {
        let json = try await client.get(path: APIEndpoint.myMotorList, query: ["source": "myList"])''')

s = s.replace(
    '''    public func loadHomeSnapshot() async throws -> HomeSnapshot {
        let json = try await client.post(path: APIEndpoint.homeData)
        return HomeSnapshot.from(json)
    }''',
    '''    public func loadHomeSnapshot() async throws -> HomeSnapshot {
        guard let vehicle = session.currentVehicle else { throw ServiceError.missingVehicle }
        let json = try await client.get(path: APIEndpoint.homeData, query: ["pkeCode": vehicle.pkeCode])
        return HomeSnapshot.from(json)
    }''')

s = s.replace(
    '''    public func loadUserCenter() async throws -> JSONObject {
        try await client.post(path: APIEndpoint.userCenterData)
    }''',
    '''    public func loadUserCenter() async throws -> JSONObject {
        try await client.get(path: APIEndpoint.userCenterData)
    }''')

s = s.replace(
    '''    public func loadFirmwareList(pkeCode: String) async throws -> [FirmwareItem] {
        let json = try await client.post(path: APIEndpoint.firmwareList, form: ["pkeCode": pkeCode])''',
    '''    public func loadFirmwareList(pkeCode: String) async throws -> [FirmwareItem] {
        let json = try await client.get(path: APIEndpoint.firmwareList, query: ["pkeCode": pkeCode])''')

s = s.replace(
    '''    public func loadFirmwareHistory(pkeCode: String) async throws -> [FirmwareItem] {
        let json = try await client.post(path: APIEndpoint.firmwareHistory, form: ["pkeCode": pkeCode])''',
    '''    public func loadFirmwareHistory(pkeCode: String) async throws -> [FirmwareItem] {
        let json = try await client.get(path: APIEndpoint.firmwareHistory, query: ["pkeCode": pkeCode])''')

s = s.replace(
    '''    public func loadInstrumentFirmware(itemCode: String) async throws -> [FirmwareItem] {
        let json = try await client.post(
            path: APIEndpoint.instrumentList,
            form: ["itemCode": itemCode]
        )''',
    '''    public func loadInstrumentFirmware(itemCode: String, firmware: String = "1") async throws -> [FirmwareItem] {
        let json = try await client.get(
            path: APIEndpoint.instrumentList,
            query: ["itemCode": itemCode, "firmware": firmware]
        )''')

s = s.replace(
    '''    public func loadFirmwareDetail(id: String) async throws -> FirmwareItem? {
        let json = try await client.post(path: APIEndpoint.firmwareByID, form: ["firmwareID": id, "id": id])''',
    '''    public func loadFirmwareDetail(id: String) async throws -> FirmwareItem? {
        let json = try await client.get(path: APIEndpoint.firmwareByID, query: ["firmwareID": id])''')

s = s.replace(
    '''    public func loadFileBaseURL() async throws -> URL? {
        let json = try await client.post(path: APIEndpoint.fileBaseURL)''',
    '''    public func loadFileBaseURL() async throws -> URL? {
        let json = try await client.get(path: APIEndpoint.fileBaseURL)''')

s = s.replace(
    '''        let json = try await client.post(
            path: APIEndpoint.selectLocation,
            form: ["carCode": pkeCode, "startTime": formatter.string(from: start), "endTime": formatter.string(from: end)]
        )''',
    '''        let json = try await client.get(
            path: APIEndpoint.selectLocation,
            query: ["carCode": pkeCode, "startTime": formatter.string(from: start), "endTime": formatter.string(from: end)]
        )''')

io.open(p, 'w', encoding='utf-8', newline='\n').write(s)
print('patched')
