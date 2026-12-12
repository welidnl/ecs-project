resource "aws_vpc" "vpc" {
  cidr_block = var.vpc-cidr_block

  tags = {
    name = "${var.project-name}-vpc"
  }
}

resource "aws_subnet" "public-subnet1" {
  vpc_id            = aws_vpc.vpc.id
  cidr_block        = var.subnet1-cidr_block
  availability_zone = "eu-west-2a"

  tags = {
    name = "${var.project-name}-subnet1"
  }
}

resource "aws_subnet" "public-subnet2" {
  vpc_id            = aws_vpc.vpc.id
  cidr_block        = var.subnet2-cidr_block
  availability_zone = "eu-west-2b"

  tags = {
    name = "${var.project-name}-subnet2"
  }
}

resource "aws_subnet" "private-subnet" {
  vpc_id            = aws_vpc.vpc.id
  cidr_block        = var.private-subnet-cidr_block
  availability_zone = "eu-west-2a"

  tags = {
    Name = "${var.project-name}-private-subnet"
  }
}

resource "aws_subnet" "private-subnet2" {
  vpc_id            = aws_vpc.vpc.id
  cidr_block        = var.private-subnet2-cidr_block # e.g. 10.0.4.0/24
  availability_zone = "eu-west-2b"

  tags = {
    Name = "${var.project-name}-private-subnet2"
  }
}

resource "aws_internet_gateway" "internet-gw" {
  vpc_id = aws_vpc.vpc.id

  tags = {
    name = "${var.project-name}-igw"
  }
}

resource "aws_route_table" "route-table" {
  vpc_id = aws_vpc.vpc.id

  route {
    cidr_block = var.rt-cidr_block
    gateway_id = aws_internet_gateway.internet-gw.id
  }

  tags = {
    name = "${var.project-name}-rt"
  }
}

resource "aws_route_table_association" "rt_subnet1_assoc" {
  subnet_id      = aws_subnet.public-subnet1.id
  route_table_id = aws_route_table.route-table.id
}

resource "aws_route_table_association" "rt_subnet2_assoc" {
  subnet_id      = aws_subnet.public-subnet2.id
  route_table_id = aws_route_table.route-table.id
}



resource "aws_eip" "nat-eip" {
  domain = "vpc"

  tags = {
    Name = "${var.project-name}-nat-eip"
  }
}

resource "aws_eip" "nat2-eip" {
  domain = "vpc"

  tags = {
    Name = "${var.project-name}-nat2-eip"
  }
}

resource "aws_nat_gateway" "nat-gw" {
  allocation_id = aws_eip.nat-eip.id
  subnet_id     = aws_subnet.public-subnet1.id

  tags = {
    Name = "${var.project-name}-nat"
  }

  depends_on = [aws_internet_gateway.internet-gw]
}

resource "aws_nat_gateway" "nat-gw2" {
  allocation_id = aws_eip.nat2-eip.id
  subnet_id     = aws_subnet.public-subnet2.id

  tags = {
    Name = "${var.project-name}-nat2"
  }

  depends_on = [aws_internet_gateway.internet-gw]
}


resource "aws_route_table" "private-route-table" {
  vpc_id = aws_vpc.vpc.id

  route {
    cidr_block     = var.rt-cidr_block
    nat_gateway_id = aws_nat_gateway.nat-gw.id
  }

  tags = {
    Name = "${var.project-name}-private-rt"
  }
}

resource "aws_route_table_association" "rt_private_subnet1_assoc" {
  subnet_id      = aws_subnet.private-subnet.id
  route_table_id = aws_route_table.private-route-table.id
}

resource "aws_route_table_association" "rt_private_subnet2_assoc" {
  subnet_id      = aws_subnet.private-subnet2.id
  route_table_id = aws_route_table.private-route-table.id
}


