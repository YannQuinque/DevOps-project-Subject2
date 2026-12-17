variable "prefix" {
  type    = string
  default = "devops-subject2"
}

variable "location" {
  type    = string
  default = "francecentral"
}

variable "node_count" {
  type    = number
  default = 1
}

variable "vm_size" {
  type    = string
  default = "Standard_B2s"
}