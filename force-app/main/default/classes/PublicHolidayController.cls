/**
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 * Class Name      : PublicHolidayController
 * Author          : <YourName>
 * Created Date    : May 29, 2026
 * Last Modified By: <YourName>
 * Last Modified On: May 29, 2026
 * Description     : This class implements for......
 *  
 * Change History  :
 *  Date          │   Author     │   Change
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 *  May 29, 2026  │ <YourName>   │ Initial version
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 */

public with sharing class PublicHolidayController {
    
    private static final String API_KEY = SYSTEM.LABEL.SA_API_Key;//'24c5e86734eb44dc4a962826324a5546e74dc42f';
    private static final String ENDPOINT = 'https://calendarific.com/api/v2/holidays';

    @AuraEnabled
    public static SearchResult searchByIdNumber(String idNumber) {
        if (String.isBlank(idNumber)) {
            throw new AuraHandledException('Please enter South Africa ID Number.');
        }

        idNumber = idNumber.trim();

        DecodedId decoded = decodeSouthAfricanId(idNumber);
        List<HolidayWrapper> holidays = fetchHolidays(decoded.birthDate.year());

        upsertSearchRecord(idNumber, decoded);
        savePublicHolidays(holidays);

        SearchResult result = new SearchResult();
        result.idNumber = idNumber;
        result.dateOfBirth = decoded.birthDate;
        result.gender = decoded.gender;
        result.saCitizen = decoded.saCitizen;
        result.holidays = holidays;
        return result;
    }

    private static DecodedId decodeSouthAfricanId(String idNumber) {
        if (!Pattern.matches('^[0-9]{13}$', idNumber)) {
            throw new AuraHandledException('ID Number must contain exactly 13 digits.');
        }

        if (!isValidLuhn(idNumber)) {
            throw new AuraHandledException('Invalid South Africa ID Number checksum.');
        }

        Integer yy = Integer.valueOf(idNumber.substring(0, 2));
        Integer mm = Integer.valueOf(idNumber.substring(2, 4));
        Integer dd = Integer.valueOf(idNumber.substring(4, 6));

        Integer currentYY = Integer.valueOf(String.valueOf(Date.today().year()).right(2));
        Integer fullYear = yy <= currentYY ? 2000 + yy : 1900 + yy;

        Date birthDate;
        try {
            birthDate = Date.newInstance(fullYear, mm, dd);
        } catch (Exception ex) {
            throw new AuraHandledException('Invalid date of birth in ID Number.');
        }

        Integer genderCode = Integer.valueOf(idNumber.substring(6, 10));
        String gender = genderCode >= 5000 ? 'Male' : 'Female';

        String citizenDigit = idNumber.substring(10, 11);
        if (citizenDigit != '0' && citizenDigit != '1') {
            throw new AuraHandledException('Invalid citizenship digit in ID Number.');
        }

        DecodedId decoded = new DecodedId();
        decoded.birthDate = birthDate;
        decoded.gender = gender;
        decoded.saCitizen = citizenDigit == '0';
        return decoded;
    }

    private static Boolean isValidLuhn(String value) {
        Integer sum = 0;
        Boolean doubleDigit = false;

        for (Integer i = value.length() - 1; i >= 0; i--) {
            Integer digit = Integer.valueOf(value.substring(i, i + 1));

            if (doubleDigit) {
                digit *= 2;
                if (digit > 9) {
                    digit -= 9;
                }
            }

            sum += digit;
            doubleDigit = !doubleDigit;
        }

        return Math.mod(sum, 10) == 0;
    }

    private static List<HolidayWrapper> fetchHolidays(Integer year) {
        HttpRequest req = new HttpRequest();
        req.setMethod('GET');
        req.setEndpoint(
            ENDPOINT +
            '?api_key=' + EncodingUtil.urlEncode(API_KEY, 'UTF-8') +
            '&country=ZA' +
            '&year=' + year +
            '&type=national'
        );

        HttpResponse res = new Http().send(req);

        if (res.getStatusCode() != 200) {
            throw new AuraHandledException('Unable to retrieve public holidays. Status: ' + res.getStatusCode());
        }

        Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
        Map<String, Object> response = (Map<String, Object>) body.get('response');
        List<Object> holidaysRaw = (List<Object>) response.get('holidays');

        List<HolidayWrapper> holidays = new List<HolidayWrapper>();

        for (Object item : holidaysRaw) {
            Map<String, Object> h = (Map<String, Object>) item;
            Map<String, Object> dateObj = (Map<String, Object>) h.get('date');

            HolidayWrapper hw = new HolidayWrapper();
            hw.name = String.valueOf(h.get('name'));
            hw.description = String.valueOf(h.get('description'));
            hw.holidayDate = Date.valueOf(String.valueOf(dateObj.get('iso')).left(10));
            holidays.add(hw);
        }

        return holidays;
    }

    private static void upsertSearchRecord(String idNumber, DecodedId decoded) {
        List<Account> existing = [
            SELECT Id, Search_Count__c
            FROM Account
            WHERE ID_Number__c = :idNumber
            LIMIT 1
        ];

        Account rec;

        if (existing.isEmpty()) {
            rec = new Account();
            rec.ID_Number__c = idNumber;
            rec.Search_Count__c = 1;
        } else {
            rec = existing[0];
            rec.Search_Count__c = rec.Search_Count__c == null ? 1 : rec.Search_Count__c + 1;
        }

        rec.Date_Of_Birth__c = decoded.birthDate;
        rec.Gender__c = decoded.gender;
        rec.SA_Citizen__c = decoded.saCitizen;

        upsert rec;
    }

    private static void savePublicHolidays(List<HolidayWrapper> holidays) {
        if (holidays.isEmpty()) {
            return;
        }

        Set<Date> holidayDates = new Set<Date>();
        Set<String> holidayNames = new Set<String>();

        for (HolidayWrapper h : holidays) {
            holidayDates.add(h.holidayDate);
            holidayNames.add(h.name);
        }

        Set<String> existingKeys = new Set<String>();

        for (Public_Holidays__c ph : [
            SELECT Id, Name, Date__c
            FROM Public_Holidays__c
            WHERE Date__c IN :holidayDates
            AND Name IN :holidayNames
        ]) {
            existingKeys.add(ph.Name + '|' + String.valueOf(ph.Date__c));
        }

        List<Public_Holidays__c> toInsert = new List<Public_Holidays__c>();

        for (HolidayWrapper h : holidays) {
            String key = h.name + '|' + String.valueOf(h.holidayDate);

            if (!existingKeys.contains(key)) {
                toInsert.add(new Public_Holidays__c(
                    Name = h.name,
                    Date__c = h.holidayDate,
                    Description__c = h.description
                ));
            }
        }

        if (!toInsert.isEmpty()) {
            insert toInsert;
        }
    }

    private class DecodedId {
        Date birthDate;
        String gender;
        Boolean saCitizen;
    }

    public class SearchResult {
        @AuraEnabled public String idNumber;
        @AuraEnabled public Date dateOfBirth;
        @AuraEnabled public String gender;
        @AuraEnabled public Boolean saCitizen;
        @AuraEnabled public List<HolidayWrapper> holidays;
    }

    public class HolidayWrapper {
        @AuraEnabled public String name;
        @AuraEnabled public String description;
        @AuraEnabled public Date holidayDate;
    }
}