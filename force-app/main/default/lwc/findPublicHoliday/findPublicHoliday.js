import { LightningElement, track } from 'lwc';
import searchByIdNumber from '@salesforce/apex/PublicHolidayController.searchByIdNumber';


export default class FindPublicHoliday extends LightningElement {
    idNumber = '';
    result;
    errorMessage;
    isButtonDisabled = true;
    isLoading = false;

    handleIdChange(event) {
        this.idNumber = event.target.value;
        this.errorMessage = null;
        this.result = null;
        
        if (!this.idNumber || !/^[0-9]{13}$/.test(this.idNumber)) {
            this.isButtonDisabled = true;
        }else{
            this.isButtonDisabled = false;
        }
    }

    async handleSearch() {
        this.errorMessage = null;
        this.result = null;

        if (!this.isValidInput()) {
            return;
        }

        this.isLoading = true;

        try {
            this.result = await searchByIdNumber({
                idNumber: this.idNumber
            });
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isLoading = false;
        }
    }

    isValidInput() {
        if (!this.idNumber || !/^[0-9]{13}$/.test(this.idNumber)) {
            this.errorMessage = 'Please enter a valid 13 digit South Africa ID Number.';
            return false;
        }

        return true;
    }

    reduceError(error) {
        if (error?.body?.message) {
            return error.body.message;
        }

        if (error?.message) {
            return error.message;
        }

        return 'Something went wrong while searching.';
    }

    get hasHolidays() {
        return this.result?.holidays?.length > 0;
    }

    get citizenLabel() {
        return this.result?.saCitizen ? 'Yes' : 'No';
    }
}